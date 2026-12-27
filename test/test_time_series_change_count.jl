# Each public function that changes the time series catalog of a System must increase
# `get_time_series_change_count`. Add a row to `_CATALOG_CHANGES` for each new one.

const _T0 = Dates.DateTime(2024, 1, 1)

_counted_single(name) = IS.SingleTimeSeries(
    name,
    TimeSeries.TimeArray(collect(range(_T0; step = Dates.Hour(1), length = 48)),
        ones(48)),
)

_counted_forecast(name) = IS.Deterministic(
    name,
    SortedDict(_T0 + Dates.Hour(24k) => ones(24) for k in 0:1),
    Dates.Hour(1),
)

# A System with a component "a" that owns the series "s", a component "b" without series,
# and an attribute on "b" that owns the series "s".
function _counted_system()
    data = IS.SystemData(; time_series_in_memory = true)
    a, b = (IS.TestComponent(name, 5) for name in ("a", "b"))
    foreach(c -> IS.add_component!(data, c), (a, b))
    key = IS.add_time_series!(data, a, _counted_single("s"))
    attribute = IS.TestSupplemental(; value = 1.0)
    IS.add_supplemental_attribute!(data, b, attribute)
    IS.add_time_series!(data, attribute, _counted_single("s"))
    return (; data, a, b, attribute, key, store = IS.get_data_store(data))
end

_store_add!(f, ts) = IS.add_time_series!(
    f.store,
    IS.get_id(f.b),
    "TestComponent",
    IS.get_owner_category(f.b),
    ts,
)

# The rows come from a second System: a store does not accept an id that it already gave.
# The array of "t" is the array of "s", which the store of `f` holds.
function _import_rows!(f)
    other = _counted_system()
    IS.add_time_series!(other.data, other.b, _counted_single("t"))
    json = IS.openapi_time_series_association_json(other.data; name = "t")
    IS.import_time_series_association_rows!(f.data, json)
    return
end

function _rolled_back!(f)
    during = Ref(0)
    @test_throws ErrorException IS.time_series_transaction(f.data) do txn
        IS.add_time_series!(txn, f.b, _counted_single("s"))
        during[] = IS.get_time_series_change_count(f.data)
        error("roll back")
    end
    # A read inside the transaction saw rows that are gone now.
    @test IS.get_time_series_change_count(f.data) > during[]
    return
end

const _CATALOG_CHANGES = [
    "add to one owner" => f -> IS.add_time_series!(f.data, f.b, _counted_single("s")),
    "add to many owners" =>
        f -> IS.add_time_series!(f.data, [f.b], _counted_single("t")),
    "add in a transaction" =>
        f -> IS.time_series_transaction(f.data) do txn
            IS.add_time_series!(txn, f.b, _counted_single("s"))
        end,
    "add a static series by owner id" => f -> _store_add!(f, _counted_single("s")),
    "add a forecast by owner id" => f -> _store_add!(f, _counted_forecast("f")),
    "clear the System" => f -> IS.clear_time_series!(f.data),
    "clear the store" => f -> IS.clear_time_series!(f.store),
    "clear one owner" => f -> IS.clear_time_series!(f.a),
    "remove by name" =>
        f -> IS.remove_time_series!(f.data, IS.SingleTimeSeries, f.a, "s"),
    "remove by key" => f -> IS.remove_time_series!(f.data, f.a, f.key),
    "remove by type" => f -> IS.remove_time_series!(f.data, IS.SingleTimeSeries),
    # The removal that `delete_existing` does also counts, so it is off.
    "transform" =>
        f -> IS.transform_single_time_series!(
            f.data, IS.DeterministicSingleTimeSeries, Dates.Hour(24),
            Dates.Hour(24);
            delete_existing = false),
    "copy" => f -> IS.copy_time_series!(f.b, f.a),
    "new component id" => f -> IS.assign_new_id!(f.data, f.a),
    "remove a component" => f -> IS.remove_component!(f.data, f.a),
    "remove an attribute" =>
        f -> IS.remove_supplemental_attribute!(f.data, f.b, f.attribute),
    "import association rows" => _import_rows!,
    "roll back a transaction" => _rolled_back!,
]

@testset "A change of the time series catalog increases the change count: $label" for (
    label,
    change!,
) in _CATALOG_CHANGES
    f = _counted_system()
    before = IS.get_time_series_change_count(f.data)
    change!(f)
    @test IS.get_time_series_change_count(f.data) > before
end

@testset "A read keeps the time series change count" begin
    f = _counted_system()
    IS.add_time_series!(f.data, f.a, _counted_forecast("f"))
    before = IS.get_time_series_change_count(f.data)
    IS.list_time_series_metadata(f.data)
    IS.list_time_series_metadata(f.a)
    IS.get_time_series(IS.SingleTimeSeries, f.a, "s")
    IS.get_static_time_series_summary_table(f.data)
    IS.get_forecast_summary_table(f.data)
    IS.get_time_series_counts(f.data)
    IS.build_forecast_reader(f.data, IS.Deterministic; resolution = Dates.Hour(1))
    IS.build_static_time_series_reader(f.data; resolution = Dates.Hour(1))
    mktempdir() do dir
        IS.serialize(f.store, joinpath(dir, "series.h5"))
    end
    @test IS.get_time_series_change_count(f.data) == before
    @test IS.get_time_series_change_count(f.store) == before
end
