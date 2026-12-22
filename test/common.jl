function create_system_data(;
    with_time_series = false,
    time_series_in_memory = false,
    with_supplemental_attributes = false,
)
    data = IS.SystemData(; time_series_in_memory = time_series_in_memory)

    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(data, component)

    if with_time_series
        # Start at the current day to match the behavior previously provided by the
        # CSV-based `ComponentsAsColumnsNoTime` parser, which some tests rely on.
        sts_resolution = Dates.Hour(1)
        sts_initial_time = Dates.DateTime(Dates.today())
        sts_data = TimeSeries.TimeArray(
            range(sts_initial_time; length = 24, step = sts_resolution),
            ones(24),
        )
        ts = IS.SingleTimeSeries(; name = "val", data = sts_data)
        IS.add_time_series!(data, component, ts)

        resolution = Dates.Hour(1)
        it1 = Dates.DateTime("2020-09-01")
        it2 = it1 + resolution
        name = "test"
        horizon_count = 24
        fdata = SortedDict(it1 => rand(horizon_count), it2 => rand(horizon_count))
        forecast = IS.Deterministic(;
            data = fdata,
            name = name,
            resolution = resolution,
        )
        IS.add_time_series!(data, component, forecast)

        for ts_type in (IS.Deterministic, IS.SingleTimeSeries)
            @assert !isempty(collect(IS.get_time_series_multiple(data; type = ts_type)))
        end
    end

    if with_supplemental_attributes
        geo_info = IS.GeographicInfo()
        IS.add_supplemental_attribute!(data, component, geo_info)
    end

    return data
end

function create_system_data_shared_time_series(;
    time_series_in_memory = false,
)
    data = IS.SystemData(;
        time_series_in_memory = time_series_in_memory,
    )

    name1 = "Component1"
    name2 = "Component2"
    component1 = IS.TestComponent(name1, 5)
    component2 = IS.TestComponent(name2, 6)
    IS.add_component!(data, component1)
    IS.add_component!(data, component2)

    ts = IS.SingleTimeSeries(; name = "val", data = create_time_array())
    IS.add_time_series!(data, component1, ts)
    IS.add_time_series!(data, component2, ts)

    return data
end

function create_time_array()
    dates = collect(
        Dates.DateTime("1/1/2020 00:00:00", "d/m/y H:M:S"):Dates.Hour(1):Dates.DateTime(
            "1/1/2020 23:00:00",
            "d/m/y H:M:S",
        ),
    )
    data = collect(1:24)
    component_name = "gen"
    return TimeSeries.TimeArray(dates, data, [component_name])
end

function create_dates(start_time::Dates.DateTime, resolution, end_time::Dates.DateTime)
    return collect(start_time:resolution:end_time)
end

function create_dates(start_time::String, resolution, end_time::String)
    return create_dates(Dates.DateTime(start_time), resolution, Dates.DateTime(end_time))
end

"""
Verifies that printing an object doesn't crash, which has happened several times.
"""
function verify_show(obj)
    io = IOBuffer()
    show(io, "text/plain", obj)
    val = String(take!(io))
    @test !isempty(val)
    return
end

get_simple_test_components() = [
    IS.TestComponent("DuplicateName", 10),
    IS.TestComponent("Component1", 11),
    IS.TestComponent("Component2", 12),
    IS.AdditionalTestComponent("DuplicateName", 20),
    IS.AdditionalTestComponent("Component3", 23),
    IS.AdditionalTestComponent("Component4", 24),
]

function create_simple_components()
    container = IS.Components(IS.TimeSeriesManager(; in_memory = true))
    IS.add_component!.(Ref(container), get_simple_test_components())
    return container
end

function create_simple_system_data()
    data = IS.SystemData()
    IS.add_component!.(Ref(data), get_simple_test_components())
    return data
end

sort_name!(x) = sort!(collect(x); by = IS.get_name)

# One forecast window of `n` values of the given element type. A key names one
# stored series, so a `TimeSeriesFunctionData{T}` can only wrap a key of `T`
# values — a fixture that always stored `Float64` could only build combinations
# the type system now rejects.
_fixture_window(::Type{Float64}, n) = rand(n)
_fixture_window(::Type{IS.LinearFunctionData}, n) =
    [IS.LinearFunctionData(i, 2i) for i in 1.0:n]
_fixture_window(::Type{IS.QuadraticFunctionData}, n) =
    [IS.QuadraticFunctionData(i, 2i, 3i) for i in 1.0:n]
_fixture_window(::Type{IS.PiecewiseLinearData}, n) =
    [IS.PiecewiseLinearData([(x = 1.0, y = i), (x = 2.0, y = 2i)]) for i in 1.0:n]
_fixture_window(::Type{IS.PiecewiseStepData}, n) =
    [IS.PiecewiseStepData([1.0, 2.0, 3.0], [i, 2i]) for i in 1.0:n]

"""
A system holding one `Deterministic` per name in `names`, returned with the real
`TimeSeriesKey` for each, in order.

A key names a store-minted association id, so tests that exercise real keys need
ones a system actually minted; a fabricated id names nothing the store can read
back.
"""
function create_forecast_key_fixture(
    names...;
    horizon_count = 24,
    element_type::Type = Float64,
)
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Hour(1)
    keys = map(names) do name
        forecast = IS.Deterministic(;
            data = SortedDict(
                initial_time => _fixture_window(element_type, horizon_count),
            ),
            name = name,
            resolution = resolution,
        )
        return IS.add_time_series!(sys, component, forecast)
    end
    return sys, keys
end

function outputs_model_index(doc::IS.OutputsDocument, name::AbstractString)
    return only(findall(model -> model.name == name, doc.models))
end

outputs_model(doc::IS.OutputsDocument, name::AbstractString) =
    IS._find_model(doc, name)

function outputs_axis_index(model::IS.OutputsModel, name::AbstractString)
    return only(findall(a -> IS.axis_name(a) == name, model.axes))
end

outputs_axis(model::IS.OutputsModel, name::AbstractString) =
    IS._find_axis(model, name)

function _with(x; kw...)
    T = typeof(x)
    vals = Dict{Symbol, Any}(k => getfield(x, k) for k in fieldnames(T))
    merge!(vals, Dict{Symbol, Any}(kw))
    return T((vals[k] for k in fieldnames(T))...)
end

function set_outputs_axis!(model::IS.OutputsModel, name::AbstractString, axis)
    model.axes[outputs_axis_index(model, name)] = axis
    return model
end

function delete_outputs_axis!(model::IS.OutputsModel, name::AbstractString)
    deleteat!(model.axes, outputs_axis_index(model, name))
    return model
end

outputs_fixture(kind::AbstractString) = joinpath(DATA_DIR, "outputs", kind, "outputs.json")

# Parse the JSON fixture `kind`, let `f!` change it, write it, and return the new path.
function outputs_fixture_with(f!, kind::AbstractString)
    raw = JSON.parse(read(outputs_fixture(kind), String))
    f!(raw)
    path = joinpath(mktempdir(), "outputs.json")
    write(path, JSON.json(raw))
    return path
end

# The schema rejects the document `doc`, at the rule that `rx` names.
function expect_schema_invalid(doc::IS.OutputsDocument, rx::Regex)
    @test_throws InfrastructureOutputSchemas.SchemaValidationError IS.validate_document(doc)
    @test_throws rx IS.validate_document(doc)
    return
end

# The schema rejects the JSON file at `path` when it is read, at the rule that `rx` names.
function expect_schema_invalid(path::AbstractString, rx::Regex)
    @test_throws InfrastructureOutputSchemas.SchemaValidationError IS.read_outputs_document(
        path,
    )
    @test_throws rx IS.read_outputs_document(path)
    return
end

const _UNWRITTEN = IS.PartStatus.UNWRITTEN
const _WRITTEN = IS.PartStatus.WRITTEN
const _SKIPPED = IS.PartStatus.SKIPPED
const _EMULATOR_UUID = "11111111-2222-3333-4444-555555555555"

# One emulation model: FlowVariable__Pipe on (time, Pipe) with `chunk` rows per chunk, an
# optimizer_stats table of `n` rows, and optionally a dataset without a status axis and a
# zero-length table.
function _emulator_doc(;
    initial = Dates.DateTime(2024, 1, 1), n::Int = 12, chunk::Int = 4,
    resolution = Dates.Minute(5), static::Bool = false, empty_table::Bool = false,
)
    time = IS.TimeAxis(initial, resolution, n)
    pipe = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 3)
    flow = IS.dataset_descriptor("FlowVariable__Pipe", "FlowVariable",
        IS.OutputAxis[time, pipe]; quantity_kind = "VolumeFlow", unit_system = IS.NU,
        natural_units = "m3/s")
    datasets = [_with(flow; chunks = [chunk, 3])]
    if static
        push!(
            datasets,
            IS.dataset_descriptor("Static__Pipe", "Static", IS.OutputAxis[pipe];
                quantity_kind = "VolumeFlow", unit_system = IS.NU, natural_units = "m3/s"),
        )
    end
    tables = [IS.OutputTable("optimizer_stats", n, [IS.OutputColumn("solve_time", "f64")])]
    if empty_table
        push!(tables, IS.OutputTable("events", 0, [IS.OutputColumn("value", "f64")]))
    end
    model = IS.OutputsModel(; name = "Emulate", model_type = "emulation",
        source_data_uuid = _EMULATOR_UUID,
        supports_realized_values_post_calculation = false,
        settings = Dict{String, Any}(), axes = IS.OutputAxis[time, pipe],
        datasets = datasets, tables = tables)
    return IS.OutputsDocument("single", IS.ProducerInfo("Test", "0.1.0", "julia $VERSION"),
        Dict(_EMULATOR_UUID => "system-1"), [model])
end

_emulator_axis_data(labels = ["p1" "p2" "p3"]) =
    Dict{Tuple{String, String}, IS.AbstractAxisData}(
        ("Emulate", "Pipe") => IS.AxisData(Int64[1 2 3], labels))
_open_emulator(dir, doc = _emulator_doc()) =
    IS.open_outputs_writer(dir, doc; axis_data = _emulator_axis_data())
# Values of FlowVariable__Pipe for `rows`, in Julia order (Pipe, time): row r holds r.
_row_values(rows) = Float64[r for _ in 1:3, r in rows]

# What HDF5 holds, read through the writer's own handle.
_stored_status(w, model, dataset) =
    IS.PartStatus.Value.(read(w.file[IS._dataset_status_path(model, dataset)]))
_stored_table_status(w, model, table) =
    IS.PartStatus.Value.(read(w.file[IS._table_status_path(model, table)]))
_stored_values(w, model, dataset) = read(w.file["/$model/datasets/$dataset"])

_open_single(dir, m = _single_meta()) =
    IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
# Write execution `e` of every dataset of the single fixture; FlowVariable__Compressor holds `e`.
function _write_single_execution!(w, m, e)
    for ((model, name), v) in _all_values(m)
        slice = collect(selectdim(v, ndims(v), e))
        if name == _NAME
            slice = fill(Float64(e), size(slice))
        end
        IS.write_execution!(w, model, name, slice, e)
    end
    return
end
function _bundles!(doc, dir)
    for name in values(IS.get_systems(doc))
        mkpath(joinpath(dir, name))
    end
    return
end
# Placeholder columns of `table` for `rows`.
function _table_rows(doc, model, table, rows)
    t = only(filter(t -> IS.get_name(t) == table, outputs_model(doc, model).tables))
    columns = IS.get_columns(t)
    return NamedTuple{Tuple(Symbol(IS.get_name(c)) for c in columns)}(
        Tuple(_column_fill(c, length(rows)) for c in columns))
end
