# Tests time_series_key_from_openapi against the store's own keys and its tag vocabulary.

function _keys_by_id(owner)
    return Dict(
        IS.get_association_id(md) => IS.get_time_series_key(md) for
        md in IS.list_time_series_metadata(owner)
    )
end

@testset "time series key from openapi: rows of every stored kind give the store's keys" begin
    initial = Dates.DateTime(2024, 1, 1)
    windows = [initial, initial + Dates.Hour(1)]
    # Two systems, so the derived forecast and the stored forecasts need not share a horizon.
    static_data, static_owner = _openapi_ts_fixture()
    IS.add_time_series!(
        static_data,
        static_owner,
        IS.SingleTimeSeries(
            "static",
            TimeSeries.TimeArray(
                [initial + Dates.Hour(i - 1) for i in 1:4],
                collect(1.0:4.0),
            ),
        ),
    )
    IS.add_time_series!(
        static_data,
        static_owner,
        IS.NonSequentialTimeSeries(
            "sparse",
            TimeSeries.TimeArray([initial, initial + Dates.Hour(5)], [1.0, 2.0]),
        ),
    )
    IS.transform_single_time_series!(
        static_data,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(2),
        Dates.Hour(1),
    )
    forecast_data, forecast_owner = _openapi_ts_fixture()
    IS.add_time_series!(
        forecast_data,
        forecast_owner,
        IS.Deterministic(;
            name = "det",
            data = SortedDict(w => collect(1.0:4.0) for w in windows),
            resolution = Dates.Hour(1),
        ),
    )
    IS.add_time_series!(
        forecast_data,
        forecast_owner,
        IS.Probabilistic(
            "prob",
            SortedDict(w => rand(4, 3) for w in windows),
            [0.1, 0.5, 0.9],
            Dates.Hour(1),
        ),
    )
    IS.add_time_series!(
        forecast_data,
        forecast_owner,
        IS.Scenarios(
            "scen",
            SortedDict(w => rand(4, 5) for w in windows),
            Dates.Hour(1),
        ),
    )
    kinds = Set{String}()
    for (data, owner) in ((static_data, static_owner), (forecast_data, forecast_owner))
        expected = _keys_by_id(owner)
        for row in (r.value for r in IS.openapi_time_series_association_rows(data))
            key = IS.time_series_key_from_openapi(row)
            @test key == expected[row.association_id]
            @test typeof(key) === typeof(expected[row.association_id])
            push!(kinds, row.time_series_type)
        end
    end
    @test kinds == Set([
        "SingleTimeSeries",
        "NonSequentialTimeSeries",
        "DeterministicSingleTimeSeries",
        "Deterministic",
        "Probabilistic",
        "Scenarios",
    ])
end

@testset "time series key from openapi: function data element types give the store's keys" begin
    for T in (
        Float64,
        IS.LinearFunctionData,
        IS.QuadraticFunctionData,
        IS.PiecewiseLinearData,
        IS.PiecewiseStepData,
    )
        sys, keys = create_forecast_key_fixture("forecast"; element_type = T)
        row = only(IS.openapi_time_series_association_rows(sys)).value
        key = IS.time_series_key_from_openapi(row)
        @test typeof(key) === typeof(only(keys))
        @test key == only(keys)
    end
end

@testset "time series key from openapi: every store element type tag maps to its type" begin
    row(kind, tag) = (association_id = 3, time_series_type = kind, element_type = tag)
    for (tag, T) in IS.InfraStore._DTYPE_BY_NAME
        @test typeof(IS.time_series_key_from_openapi(row("SingleTimeSeries", tag))) ===
              IS.TimeSeriesKey{IS.SingleTimeSeries{T}}
    end
    for tag in keys(IS.InfraStore.DEFAULT_ELEMENT_TYPES)
        key = IS.time_series_key_from_openapi(row("Deterministic", string(tag)))
        @test typeof(key) ===
              IS.TimeSeriesKey{IS.Deterministic{IS._IS_ELEMENT_TYPES[tag]}}
    end
    for (tag, N) in (("tuple(2,f64)", 2), ("tuple( 3 , f64 )", 3))
        @test typeof(IS.time_series_key_from_openapi(row("SingleTimeSeries", tag))) ===
              IS.TimeSeriesKey{IS.SingleTimeSeries{NTuple{N, Float64}}}
    end
    for (store_type, is_type) in IS._INFRASTORE_TYPE_PAIRS
        key = IS.time_series_key_from_openapi(row(string(nameof(store_type)), "f64"))
        @test typeof(key) === IS.TimeSeriesKey{is_type{Float64}}
        @test IS.get_association_id(key) == 3
    end
    @test_throws "time series association 3: unknown time_series_type \"Hourly\"" IS.time_series_key_from_openapi(
        row("Hourly", "f64"),
    )
    @test_throws "time series association 3: unknown element_type \"c128\"" IS.time_series_key_from_openapi(
        row("SingleTimeSeries", "c128"),
    )
    @test_throws "time series association 3: unknown element_type \"tuple(2,i64)\"" IS.time_series_key_from_openapi(
        row("SingleTimeSeries", "tuple(2,i64)"),
    )
end
