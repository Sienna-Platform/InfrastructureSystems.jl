# Windows derived from SingleTimeSeries, alone and joined with stored forecasts.

const _WT0 = Dates.DateTime("2024-01-01T00:00:00")

# `specs` lists (component name, resolution, length, lead): a series that starts `lead`
# steps before `_WT0`.
function _window_data(specs)
    data = IS.SystemData(; time_series_in_memory = true)
    names = unique(first.(specs))
    components =
        Dict(n => IS.TestComponent(n, i) for (i, n) in enumerate(names))
    foreach(c -> IS.add_component!(data, c), values(components))
    values_by_key = Dict()
    for (name, resolution, len, lead) in specs
        series =
            collect(1.0:len) .+ 1000 * findfirst(==(name), names) .+
            Dates.value(Dates.Millisecond(resolution)) / 1000
        values_by_key[(name, Dates.Millisecond(resolution))] = series
        IS.add_time_series!(
            data,
            components[name],
            IS.SingleTimeSeries("v", _WT0 - lead * resolution, resolution, series),
        )
    end
    return data, components, values_by_key
end

@testset "Windows from SingleTimeSeries at several resolutions" begin
    for resolution in (Dates.Minute(5), Dates.Hour(1), Dates.Second(90)),
        (horizon_steps, interval_steps, len) in
        ((4, 3, 48), (12, 24, 97), (48, 12, 97), (1, 1, 48))

        # the same name on the same owner at a second resolution
        data, _, series = _window_data([
            ("a", resolution, len, 0),
            ("b", resolution, len, 0),
            ("a", Dates.Minute(30), 60, 0),
        ])
        interval = resolution * interval_steps
        parameters = IS.derive_forecast_parameters(
            data;
            horizon = resolution * horizon_steps,
            interval = interval,
            resolution = resolution,
        )
        @test parameters.count == div(len - horizon_steps, interval_steps) + 1
        reader = IS._build_single_time_series_window_reader(
            data; parameters = parameters, name = "v")
        @test length(reader) == 2
        for k in 0:(parameters.count - 1)
            IS.read_forecast_window!(reader, _WT0 + k * interval)
            for (i, entry) in enumerate(IS.get_forecast_reader_entries(reader))
                first_row = k * interval_steps + 1
                @test IS.get_forecast_window(reader, i) ==
                      series[(IS.get_name(entry.owner), Dates.Millisecond(resolution))][first_row:(first_row + horizon_steps - 1)]
            end
        end
    end
end

@testset "Derived window parameters reject what does not fit the resolution" begin
    data, _, _ = _window_data([
        ("a", Dates.Hour(1), 48, 0),
        ("a", Dates.Minute(5), 576, 0),
        ("b", Dates.Hour(1), 48, 0),
    ])
    derive(horizon, interval, resolution) = IS.derive_forecast_parameters(
        data; horizon = horizon, interval = interval, resolution = resolution)
    @test_throws IS.ConflictingInputsError derive(
        Dates.Minute(90), Dates.Hour(1), Dates.Hour(1))
    @test_throws IS.ConflictingInputsError derive(
        Dates.Hour(24), Dates.Minute(30), Dates.Hour(1))
    @test_throws IS.ConflictingInputsError derive(
        Dates.Hour(24), Dates.Hour(24), Dates.Minute(15))
    # an interval that does not divide the horizon, and one longer than the horizon
    @test derive(Dates.Hour(24), Dates.Hour(5), Dates.Hour(1)).count == 5
    @test derive(Dates.Hour(12), Dates.Hour(24), Dates.Hour(1)).count == 2
end

@testset "Forecast window reader: a forecast grid with series that start earlier or end later" begin
    resolution = Dates.Minute(5)
    horizon, interval = 6, 4
    data, components, series = _window_data([
        ("static", resolution, 40, 3),
        ("longer", resolution, 90, 0),
        ("short", resolution, 10, 0),
        ("offgrid", Dates.Hour(1), 40, 0),
    ])
    forecast_owner = IS.TestComponent("forecast", 9)
    IS.add_component!(data, forecast_owner)
    windows = Dict(
        _WT0 + k * interval * resolution => collect(1.0:horizon) .+ 100 * k for k in 0:4
    )
    IS.add_time_series!(
        data,
        forecast_owner,
        IS.Deterministic("v", windows, resolution, interval * resolution),
    )
    parameters = IS.get_forecast_parameters(data; resolution = resolution)
    @test parameters.initial_timestamp == _WT0
    @test parameters.count == 5
    reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
    for k in 0:4
        time = _WT0 + k * interval * resolution
        IS.read_forecast_window!(reader, time)
        window(owner) = IS.get_forecast_window(
            reader, IS.get_forecast_entry_index(reader, owner))
        @test window(forecast_owner) == windows[time]
        rows = (k * interval + 1):(k * interval + horizon)
        key(name) = (name, Dates.Millisecond(resolution))
        @test window(components["static"]) == series[key("static")][rows .+ 3]
        @test window(components["longer"]) == series[key("longer")][rows]
    end
    static =
        IS._build_single_time_series_window_reader(
            data;
            parameters = parameters,
            name = "v",
        )
    for r in (reader, static)
        @test_throws IS.ConflictingInputsError IS.get_forecast_entry_index(
            r, components["short"])
    end
    # Data at another resolution only: the reader has no entry and records no reason.
    @test_throws ArgumentError IS.get_forecast_entry_index(reader, components["offgrid"])
end

@testset "Forecast window reader: an owner with both types fails only when it is read" begin
    data, components, _ =
        _window_data([("a", Dates.Hour(1), 48, 0), ("b", Dates.Hour(1), 48, 0)])
    IS.add_time_series!(
        data,
        components["a"],
        IS.Deterministic("v", Dict(_WT0 => ones(24)), Dates.Hour(1), Dates.Hour(24)),
    )
    parameters = IS.derive_forecast_parameters(
        data;
        horizon = Dates.Hour(24), interval = Dates.Hour(24), resolution = Dates.Hour(1),
    )
    reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
    IS.read_forecast_window!(reader, _WT0)
    @test length(
        IS.get_forecast_window(
            reader, IS.get_forecast_entry_index(reader, components["b"])),
    ) == 24
    @test_throws IS.ConflictingInputsError IS.get_forecast_entry_index(
        reader, components["a"])
end

@testset "A read after a failed read gives a correct window" begin
    data, _, series = _window_data([("a", Dates.Hour(1), 72, 0)])
    parameters = IS.derive_forecast_parameters(
        data;
        horizon = Dates.Hour(24), interval = Dates.Hour(5), resolution = Dates.Hour(1),
    )
    reader =
        IS._build_single_time_series_window_reader(
            data;
            parameters = parameters,
            name = "v",
        )
    IS.read_forecast_window!(reader, _WT0 + Dates.Hour(45))
    # A grid with more windows than the data makes the read fail after some steps.
    reader.parameters = IS.ForecastParameters(;
        horizon = parameters.horizon,
        initial_timestamp = parameters.initial_timestamp,
        interval = parameters.interval,
        count = parameters.count + 5,
        resolution = parameters.resolution,
    )
    @test_throws Exception IS.read_forecast_window!(reader, _WT0 + Dates.Hour(50))
    reader.parameters = parameters
    IS.read_forecast_window!(reader, _WT0 + Dates.Hour(45))
    @test IS.get_forecast_window(reader, 1) ==
          series[("a", Dates.Millisecond(Dates.Hour(1)))][46:69]
end

@testset "Equal periods of different types give equal windows" begin
    data, _, _ = _window_data([("a", Dates.Hour(1), 72, 0)])
    grid(period) = IS.derive_forecast_parameters(
        data; horizon = period, interval = period, resolution = Dates.Hour(1))
    days, hours = grid(Dates.Day(1)), grid(Dates.Hour(24))
    @test days.count == hours.count == 3
    @test Dates.Millisecond(days.interval) == Dates.Millisecond(hours.interval)
end

# The reader's own memory, without the store and the components it refers to.
_reader_bytes(reader) = Base.summarysize(
    reader; exclude = Union{IS.InfrastructureSystemsComponent, IS.InfraStore.Store})

@testset "The window reader's memory does not grow with the series length" begin
    sizes = map((100, 10_000)) do len
        data, _, _ = _window_data(
            [("a", Dates.Hour(1), len, 0), ("b", Dates.Hour(1), len, 0)])
        parameters = IS.derive_forecast_parameters(
            data;
            horizon = Dates.Hour(48),
            interval = Dates.Hour(24),
            resolution = Dates.Hour(1),
        )
        reader = IS._build_single_time_series_window_reader(
            data; parameters = parameters, name = "v")
        IS.read_forecast_window!(reader, _WT0)
        IS.get_forecast_window(reader, 1)
        return _reader_bytes(reader)
    end
    @test sizes[1] == sizes[2]
end

@testset "A rolled, repeated, jumped or rewound window has the right values" begin
    data, _, series = _window_data([("a", Dates.Hour(1), 200, 0)])
    parameters = IS.derive_forecast_parameters(
        data;
        horizon = Dates.Hour(24),
        interval = Dates.Hour(5),
        resolution = Dates.Hour(1),
    )
    reader = IS._build_single_time_series_window_reader(
        data; parameters = parameters, name = "v")
    for k in (0, 1, 2, 2, 20, 3, 4, 0, 1)
        IS.read_forecast_window!(reader, _WT0 + k * Dates.Hour(5))
        @test IS.get_forecast_window(reader, 1) ==
              series[("a", Dates.Millisecond(Dates.Hour(1)))][(5k + 1):(5k + 24)]
    end
end

# A stored forecast with three windows, 6 hours apart.
function _forecast_data()
    data = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("a", 1)
    IS.add_component!(data, component)
    windows = Dict(_WT0 + k * Dates.Hour(6) => collect(1.0:24) .+ 100k for k in 0:2)
    IS.add_time_series!(
        data,
        component,
        IS.Deterministic("v", windows, Dates.Hour(1), Dates.Hour(6)),
    )
    return data, component, windows
end

@testset "A stored forecast read after a failed read gives a correct window" begin
    data, _, windows = _forecast_data()
    reader = IS.build_forecast_reader(
        data, IS.Deterministic; resolution = Dates.Hour(1), name = "v")
    # No window access before the failed read: a cached window hides the error.
    IS.read_forecast_window!(reader, _WT0)
    @test_throws Exception IS.read_forecast_window!(reader, _WT0 + Dates.Hour(1))
    IS.read_forecast_window!(reader, _WT0)
    @test IS.get_forecast_window(reader, 1) == windows[_WT0]
end

@testset "A read of static values after a failed read gives the correct value" begin
    data, components, series = _window_data([("a", Dates.Hour(1), 48, 0)])
    reader = IS.build_static_time_series_reader(data; resolution = Dates.Hour(1))
    # No value access before the failed read: a cached value hides the error.
    IS.read_static_time_series_values!(reader, _WT0)
    @test_throws Exception IS.read_static_time_series_values!(
        reader, _WT0 + Dates.Minute(30))
    IS.read_static_time_series_values!(reader, _WT0)
    @test IS.get_static_time_series_value(reader, 1) ==
          series[("a", Dates.Millisecond(Dates.Hour(1)))][1]
end

@testset "Forecast window reader: a forecast at another interval stops only its owner" begin
    for with_selected in (false, true)
        data, components, series = _window_data([("b", Dates.Hour(1), 48, 0)])
        other = IS.TestComponent("other", 2)
        IS.add_component!(data, other)
        IS.add_time_series!(
            data,
            other,
            IS.Deterministic(
                "v",
                Dict(_WT0 + k * Dates.Hour(1) => ones(24) for k in 0:2),
                Dates.Hour(1),
                Dates.Hour(1),
            ),
        )
        selected = IS.TestComponent("selected", 3)
        windows = Dict(_WT0 + k * Dates.Hour(24) => fill(2.0 + k, 24) for k in 0:1)
        if with_selected
            IS.add_component!(data, selected)
            IS.add_time_series!(
                data,
                selected,
                IS.Deterministic("v", windows, Dates.Hour(1), Dates.Hour(24)),
            )
        end
        parameters = IS.derive_forecast_parameters(
            data;
            horizon = Dates.Hour(24),
            interval = Dates.Hour(24),
            resolution = Dates.Hour(1),
        )
        reader = IS.build_forecast_window_reader(
            data; parameters = parameters, name = "v", interval = Dates.Hour(24))
        IS.read_forecast_window!(reader, _WT0 + Dates.Hour(24))
        window(owner) = IS.get_forecast_window(
            reader, IS.get_forecast_entry_index(reader, owner))
        @test window(components["b"]) ==
              series[("b", Dates.Millisecond(Dates.Hour(1)))][25:48]
        if with_selected
            @test window(selected) == windows[_WT0 + Dates.Hour(24)]
        end
        # A forecast at another interval only: the reader has no entry.
        @test_throws ArgumentError IS.get_forecast_entry_index(reader, other)
    end
end

@testset "Forecast window reader rejects stored forecasts on another grid" begin
    data, component, windows = _forecast_data()
    grid = (;
        horizon = Dates.Hour(24),
        initial_timestamp = _WT0,
        interval = Dates.Hour(6),
        count = 3,
        resolution = Dates.Hour(1),
    )
    build(mismatch, interval = nothing) = IS.build_forecast_window_reader(
        data;
        parameters = IS.ForecastParameters(; merge(grid, mismatch)...),
        name = "v",
        interval = interval,
    )
    for mismatch in (
        (; interval = Dates.Hour(1)),
        (; initial_timestamp = _WT0 + Dates.Hour(6), count = 2),
        (; horizon = Dates.Hour(25)),
    )
        @test_throws IS.ConflictingInputsError build(mismatch)
    end
    @test_throws summary(component) build((; horizon = Dates.Hour(25)))
    # An interval that no stored forecast has stops only the lookup of the owner.
    other = build((;), Dates.Hour(1))
    @test_throws ArgumentError IS.get_forecast_entry_index(other, component)
    # A shorter grid reads the longer stored forecast.
    for interval in (nothing, Dates.Hour(6))
        reader = build((; horizon = Dates.Hour(12), count = 2), interval)
        IS.read_forecast_window!(reader, _WT0)
        @test IS.get_forecast_window(
            reader, IS.get_forecast_entry_index(reader, component)) == windows[_WT0]
    end
end

@testset "Forecast window reader accepts the zero interval of a single stored window" begin
    data = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("a", 1)
    IS.add_component!(data, component)
    IS.add_time_series!(
        data,
        component,
        IS.Deterministic("v", Dict(_WT0 => ones(24)), Dates.Hour(1), Dates.Hour(0)),
    )
    stored = IS.get_forecast_parameters(data; resolution = Dates.Hour(1))
    day = IS.ForecastParameters(;
        horizon = stored.horizon,
        initial_timestamp = _WT0,
        interval = Dates.Hour(24),
        count = 1,
        resolution = Dates.Hour(1),
    )
    for parameters in (stored, day)
        reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
        IS.read_forecast_window!(reader, _WT0)
        @test IS.get_forecast_window(reader, 1) == ones(24)
    end
end

@testset "Forecast window reader: two series of one name that differ in features" begin
    data, components, _ = _window_data([("a", Dates.Hour(1), 48, 0)])
    IS.add_time_series!(
        data,
        components["a"],
        IS.SingleTimeSeries("v", _WT0, Dates.Hour(1), ones(48));
        features = Dict("scenario" => "high"),
    )
    parameters = IS.derive_forecast_parameters(
        data;
        horizon = Dates.Hour(24), interval = Dates.Hour(24), resolution = Dates.Hour(1),
    )
    reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
    @test_throws ArgumentError IS.get_forecast_entry_index(reader, components["a"])
    @test_throws ["series v", "TestComponent"] IS.get_forecast_entry_index(
        reader, components["a"])
    @test_throws !contains("`features`") IS.get_forecast_entry_index(
        reader, components["a"])
    static_reader = IS._build_single_time_series_window_reader(
        data; parameters = parameters, name = "v")
    @test_throws ["series v", !contains("`features`")] IS.get_forecast_entry_index(
        static_reader, components["a"])
end

@testset "A rolled window has the right values for several element types" begin
    data = IS.SystemData(; time_series_in_memory = true)
    len = 72
    series = [
        [
            IS.PiecewiseLinearData([(0.0, 0.0), (1.0, Float64(t)), (2.0, 3.0 * t)])
            for t in 1:len
        ],
        [100.0 * t + 10 * i + j for t in 1:len, i in 1:2, j in 1:3],
        collect(1.0:len),
    ]
    components = [IS.TestComponent("c$i", i) for i in eachindex(series)]
    for (component, values) in zip(components, series)
        IS.add_component!(data, component)
        IS.add_time_series!(
            data,
            component,
            IS.SingleTimeSeries("v", _WT0, Dates.Hour(1), values),
        )
    end
    parameters = IS.derive_forecast_parameters(
        data;
        horizon = Dates.Hour(12), interval = Dates.Hour(5), resolution = Dates.Hour(1),
    )
    reader =
        IS._build_single_time_series_window_reader(
            data;
            parameters = parameters,
            name = "v",
        )
    @test IS.get_num_forecast_groups(reader) == 3
    # a shift, a shift, a jump, a shift, a rewind, a shift
    for k in (0, 1, 2, 9, 10, 3, 4)
        IS.read_forecast_window!(reader, _WT0 + k * Dates.Hour(5))
        rows = (5k + 1):(5k + 12)
        for (component, values) in zip(components, series)
            window = IS.get_forecast_window(
                reader, IS.get_forecast_entry_index(reader, component))
            @test window == selectdim(values, 1, rows)
        end
    end
end

@testset "An interval that is not a multiple of the resolution is rejected" begin
    data, _, _ = _window_data([("a", Dates.Hour(1), 48, 0)])
    parameters = IS.ForecastParameters(;
        horizon = Dates.Hour(24),
        initial_timestamp = _WT0,
        interval = Dates.Minute(90),
        count = 3,
        resolution = Dates.Hour(1),
    )
    for build in
        (IS._build_single_time_series_window_reader, IS.build_forecast_window_reader)
        @test_throws IS.ConflictingInputsError build(
            data; parameters = parameters, name = "v")
    end
end

@testset "A lookup error names the component" begin
    data, components, _ = _window_data([("short_one", Dates.Hour(1), 10, 0)])
    parameters = IS.ForecastParameters(;
        horizon = Dates.Hour(24),
        initial_timestamp = _WT0,
        interval = Dates.Hour(24),
        count = 1,
        resolution = Dates.Hour(1),
    )
    reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
    @test_throws summary(components["short_one"]) IS.get_forecast_entry_index(
        reader, components["short_one"])
end

@testset "Forecast window reader ignores DeterministicSingleTimeSeries rows" begin
    for interval in (Dates.Hour(6), Dates.Hour(12))
        data, component, windows = _forecast_data()
        static = IS.TestComponent("static", 2)
        IS.add_component!(data, static)
        series = collect(1.0:36.0)
        IS.add_time_series!(
            data, static, IS.SingleTimeSeries("v", _WT0, Dates.Hour(1), series))
        # A forecast that comes after the view in the InfraStore reader.
        later = IS.TestComponent("later", 3)
        IS.add_component!(data, later)
        IS.add_time_series!(data, later,
            IS.Deterministic(
                "v",
                Dict(k => 2 .* v for (k, v) in windows),
                Dates.Hour(1),
                Dates.Hour(6),
            ),
        )
        IS.transform_single_time_series!(
            data, IS.DeterministicSingleTimeSeries, Dates.Hour(24), interval)
        parameters = IS.get_forecast_parameters(data; interval = Dates.Hour(6))
        reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
        IS.read_forecast_window!(reader, _WT0 + Dates.Hour(6))
        @test length(reader) == 3
        window(owner) = IS.get_forecast_window(
            reader, IS.get_forecast_entry_index(reader, owner))
        @test window(component) == windows[_WT0 + Dates.Hour(6)]
        @test window(later) == 2 .* windows[_WT0 + Dates.Hour(6)]
        @test window(static) == series[7:30]
    end
end

@testset "An owner with both types does not define or block the forecast part" begin
    data, components, series =
        _window_data([("a", Dates.Hour(1), 48, 0), ("b", Dates.Hour(1), 48, 0)])
    IS.add_time_series!(
        data,
        components["a"],
        IS.Deterministic("v", Dict(_WT0 => ones(24)), Dates.Hour(1), Dates.Hour(24)),
    )
    parameters = IS.derive_forecast_parameters(
        data;
        horizon = Dates.Hour(24), interval = Dates.Hour(24), resolution = Dates.Hour(1),
    )
    reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
    IS.read_forecast_window!(reader, _WT0 + Dates.Hour(24))
    @test IS.get_forecast_window(
        reader, IS.get_forecast_entry_index(reader, components["b"])) ==
          series[("b", Dates.Millisecond(Dates.Hour(1)))][25:48]
    @test_throws ["mutually exclusive"] IS.get_forecast_entry_index(
        reader, components["a"])
end

@testset "Forecast window reader with one window reads stored forecasts of two intervals" begin
    data = IS.SystemData(; time_series_in_memory = true)
    components = [IS.TestComponent("c$i", i) for i in 1:2]
    intervals = (Dates.Hour(0), Dates.Hour(6))
    for (i, (component, interval)) in enumerate(zip(components, intervals))
        IS.add_component!(data, component)
        IS.add_time_series!(
            data,
            component,
            IS.Deterministic("v", Dict(_WT0 => fill(1.0 * i, 24)), Dates.Hour(1), interval),
        )
    end
    parameters = IS.ForecastParameters(;
        horizon = Dates.Hour(24),
        initial_timestamp = _WT0,
        interval = Dates.Hour(0),
        count = 1,
        resolution = Dates.Hour(1),
    )
    reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
    IS.read_forecast_window!(reader, _WT0)
    @test length(reader) == 2
    for (i, component) in enumerate(components)
        @test IS.get_forecast_window(
            reader, IS.get_forecast_entry_index(reader, component)) == fill(1.0 * i, 24)
    end
end

@testset "A lookup of an owner of another system with the same id fails" begin
    data, components, _ = _window_data([("a", Dates.Hour(1), 48, 0)])
    forecast_data, forecast_owner, _ = _forecast_data()
    _, others, _ = _window_data([("x", Dates.Hour(1), 48, 0)])
    other = others["x"]
    @test IS.get_id(other) == IS.get_id(components["a"]) == IS.get_id(forecast_owner)
    static = IS.build_static_time_series_reader(data; resolution = Dates.Hour(1))
    @test_throws ["has no time series of"] IS.get_static_time_series_entry_index(
        static, other)
    for (source, grid) in (
        (
            data,
            IS.derive_forecast_parameters(
                data;
                horizon = Dates.Hour(24),
                interval = Dates.Hour(24),
                resolution = Dates.Hour(1),
            ),
        ),
        (forecast_data, IS.get_forecast_parameters(forecast_data)),
    )
        reader = IS.build_forecast_window_reader(source; parameters = grid, name = "v")
        @test_throws ["has no time series of"] IS.get_forecast_entry_index(reader, other)
    end
end

@testset "Forecast window reader: an owner that it cannot read is an error" begin
    data, components, _ = _window_data([("a", Dates.Hour(1), 48, 0)])
    parameters = IS.derive_forecast_parameters(
        data;
        horizon = Dates.Hour(24),
        interval = Dates.Hour(24),
        resolution = Dates.Hour(1),
    )
    short = IS.TestComponent("short", 2)
    IS.add_component!(data, short)
    IS.add_time_series!(
        data,
        short,
        IS.SingleTimeSeries("v", _WT0, Dates.Hour(1), ones(12)),
    )
    reader = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
    @test IS.get_forecast_entry_index(reader, components["a"]) == 1
    @test_throws IS.ConflictingInputsError IS.get_forecast_entry_index(reader, short)
    IS.add_time_series!(
        data,
        components["a"],
        IS.SingleTimeSeries("v", _WT0, Dates.Hour(1), ones(48));
        features = Dict("model_year" => "2030"),
    )
    twice = IS.build_forecast_window_reader(data; parameters = parameters, name = "v")
    @test_throws ArgumentError IS.get_forecast_entry_index(twice, components["a"])
end

@testset "A horizon that is not a multiple of the resolution is rejected" begin
    data, _, _ = _window_data([("a", Dates.Hour(1), 48, 0)])
    parameters = IS.ForecastParameters(;
        horizon = Dates.Minute(90),
        initial_timestamp = _WT0,
        interval = Dates.Hour(1),
        count = 3,
        resolution = Dates.Hour(1),
    )
    for build in
        (IS._build_single_time_series_window_reader, IS.build_forecast_window_reader)
        @test_throws ["horizon", "multiple"] build(
            data; parameters = parameters, name = "v")
    end
    # No static series covers the windows.
    stored = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("a", 1)
    IS.add_component!(stored, component)
    windows = Dict(_WT0 + Dates.Hour(k) => ones(24) for k in 0:2)
    IS.add_time_series!(stored, component, IS.Deterministic("v", windows, Dates.Hour(1)))
    @test_throws ["horizon", "multiple"] IS.build_forecast_window_reader(
        stored; parameters = parameters, name = "v")
end

@testset "A zero interval is rejected if the grid has more than one window" begin
    data, _, _ = _window_data([("a", Dates.Hour(1), 48, 0)])
    grid(count) = IS.ForecastParameters(;
        horizon = Dates.Hour(24),
        initial_timestamp = _WT0,
        interval = Dates.Hour(0),
        count = count,
        resolution = Dates.Hour(1),
    )
    for build in
        (IS._build_single_time_series_window_reader, IS.build_forecast_window_reader)
        @test_throws ["interval", "count"] build(data; parameters = grid(2), name = "v")
        @test length(build(data; parameters = grid(1), name = "v")) == 1
    end
end

# The number of catalog rows that `f` decodes. Each query decodes each of its rows one time.
function _decoded_catalog_rows(f)
    row_type = typeof(IS.InfraStore.JSON.parse("{}"))
    count = Ref(0)
    @eval IS.InfraStore function _decode_metadata(r::$row_type)
        $count[] += 1
        return invoke(_decode_metadata, Tuple{AbstractDict}, r)
    end
    try
        Base.invokelatest(f)
    finally
        Base.delete_method(which(IS.InfraStore._decode_metadata, (row_type,)))
    end
    return count[]
end

@testset "The window reader reads each catalog row one time" begin
    data = IS.SystemData(; time_series_in_memory = true)
    components = [IS.TestComponent(n, i) for (i, n) in enumerate(("a", "b", "c"))]
    foreach(c -> IS.add_component!(data, c), components)
    attribute = IS.TestSupplemental(; value = 1.0)
    IS.add_supplemental_attribute!(data, first(components), attribute)
    forecast = IS.Deterministic(
        "v",
        SortedDict(_WT0 + Dates.Day(k) => collect(1.0:24.0) .+ k for k in 0:1),
        Dates.Hour(1),
    )
    # The inner reader also has the forecast of the attribute.
    for owner in (components[1], components[2], attribute)
        IS.add_time_series!(data, owner, forecast)
    end
    IS.add_time_series!(
        data,
        components[3],
        IS.SingleTimeSeries("v", _WT0, Dates.Hour(1), collect(1.0:48.0)),
    )
    parameters = IS.get_forecast_parameters(data; resolution = Dates.Hour(1))
    readers = []
    count = _decoded_catalog_rows() do
        push!(readers, IS.build_forecast_window_reader(data; parameters, name = "v"))
    end
    @test count == 4
    reader = only(readers)
    owners = [e.owner for e in IS.get_forecast_reader_entries(reader)]
    @test Set(owners) == Set([components; attribute])
end
