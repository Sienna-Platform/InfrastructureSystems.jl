# Type claims by dispatch: `isa` is not house style.
_is_deterministic(::IS.Deterministic) = true
_is_deterministic(::Any) = false

@testset "Test add forecasts on the fly from dict" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    data =
        SortedDict(initial_time => rand(horizon_count), other_time => rand(horizon_count))

    forecast = IS.Deterministic(; data = data, name = name, resolution = resolution)
    key = IS.add_time_series!(sys, component, forecast)
    @test key isa IS.TimeSeriesKey{<:IS.Forecast}
    # The descriptive columns live on the catalog row, not on the key.
    md = only(IS.list_time_series_metadata(component; name = name))
    @test IS.get_time_series_key(md) == key
    @test IS.get_name(md) == name
    @test IS.get_horizon(md) == horizon_count * resolution
    @test IS.get_resolution(md) == resolution
    var1 =
        IS.get_time_series(IS.Deterministic, component, name; start_time = initial_time)
    @test length(var1) == 2
    @test IS.get_horizon_count(var1) == horizon_count
    @test IS.get_initial_timestamp(var1) == initial_time

    var2 = IS.get_time_series(
        IS.Deterministic,
        component,
        name;
        start_time = initial_time,
        count = 2,
    )
    @test length(var2) == 2

    var3 =
        IS.get_time_series(IS.Deterministic, component, name; start_time = other_time)
    @test length(var2) == 2
    # Throws errors
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        name;
        start_time = initial_time,
        count = 3,
    )
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        name;
        start_time = other_time,
        count = 2,
    )
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        name;
        start_time = other_time + resolution,
    )

    count = IS.get_count(var2)
    @test count == 2

    window1 = IS.get_window(var2, initial_time)
    @test window1 isa TimeSeries.TimeArray
    @test TimeSeries.timestamp(window1)[1] == initial_time
    window2 = IS.get_window(var2, other_time)
    @test window2 isa TimeSeries.TimeArray
    @test TimeSeries.timestamp(window2)[1] == other_time

    found = 0
    for ta in IS.iterate_windows(var2)
        @test ta isa TimeSeries.TimeArray
        found += 1
        if found == 1
            @test TimeSeries.timestamp(ta)[1] == initial_time
        else
            @test TimeSeries.timestamp(ta)[1] == other_time
        end
    end
    @test found == count
end

@testset "Test add Deterministic" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    data = Dict(initial_time => rand(horizon_count), other_time => rand(horizon_count))
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    forecast = IS.Deterministic(name, data, resolution)
    @test IS.get_initial_timestamp(forecast) == initial_time
    IS.add_time_series!(sys, component, forecast)
    @test IS.has_time_series(component)
    # The (owner, name) form matches any time series type, so it must find a
    # name stored only as a forecast.
    @test IS.has_time_series(component, name)
    @test !IS.has_time_series(component, "nonexistent")

    data_ts = Dict(
        initial_time => TimeSeries.TimeArray(
            range(initial_time; length = horizon_count, step = resolution),
            rand(horizon_count),
        ),
        other_time => TimeSeries.TimeArray(
            range(other_time; length = horizon_count, step = resolution),
            rand(horizon_count),
        ),
    )
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    forecast = IS.Deterministic(name, data_ts)
    @test IS.get_initial_timestamp(forecast) == initial_time
    IS.add_time_series!(sys, component, forecast)
    @test IS.has_time_series(component)

    data_ts_two_cols = Dict(
        initial_time => TimeSeries.TimeArray(
            range(initial_time; length = horizon_count, step = resolution),
            rand(horizon_count, 2),
        ),
        other_time => TimeSeries.TimeArray(
            range(other_time; length = horizon_count, step = resolution),
            rand(horizon_count, 2),
        ),
    )
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    @test_throws ArgumentError IS.Deterministic(name, data_ts_two_cols)

    invalid_horizon_count =
        SortedDict(initial_time => Float64[], other_time => Float64[])
    forecast = IS.Deterministic(;
        data = invalid_horizon_count,
        name = name,
        resolution = resolution,
    )
    @test_throws ArgumentError IS.add_time_series!(sys, component, forecast)
end

@testset "Test add forecast with different horizons" begin
    sys = IS.SystemData()
    name = "Component"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    initial_time = Dates.DateTime("2020-01-01")
    horizon_count = 24

    name = "test1"
    data = SortedDict(
        initial_time => rand(24),
        initial_time + Dates.Hour(1) => rand(24),
        initial_time + Dates.Hour(2) => rand(25),
    )
    forecast = IS.Deterministic(name, data, resolution)
    @test_throws DimensionMismatch IS.add_time_series!(sys, component, forecast)
end

@testset "Test add forecast with invalid horizon" begin
    sys = IS.SystemData()
    name = "Component"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    initial_time = Dates.DateTime("2020-01-01")
    horizon_count = 0

    name = "test1"
    data = SortedDict(
        initial_time => rand(horizon_count),
        initial_time + Dates.Hour(1) => rand(horizon_count),
    )
    forecast = IS.Deterministic(name, data, resolution)
    @test_throws ArgumentError IS.add_time_series!(sys, component, forecast)
end

@testset "Test add forecast with inconsistent interval" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    resolution = Dates.Minute(5)
    initial_time = Dates.DateTime("2020-01-01")
    horizon_count = 24

    name = "test1"
    one_dim_data = SortedDict(
        initial_time => rand(horizon_count),
        initial_time + Dates.Hour(1) => rand(horizon_count),
        initial_time + Dates.Hour(3) => rand(horizon_count),
    )
    two_dim_data = SortedDict(
        initial_time => rand(horizon_count, 99),
        initial_time + Dates.Hour(1) => rand(horizon_count, 99),
        initial_time + Dates.Hour(3) => rand(horizon_count, 99),
    )

    deterministic = IS.Deterministic(name, one_dim_data, resolution)
    probabilistic = IS.Probabilistic(name, two_dim_data, rand(99), resolution)
    scenarios = IS.Scenarios(name, two_dim_data, resolution)
    for forecast in (deterministic, probabilistic, scenarios)
        @test_throws IS.ConflictingInputsError IS.add_time_series!(sys, component, forecast)
    end
end

@testset "Test forecasts differing only by interval" begin
    # Two forecasts with the same name and resolution but different intervals are
    # legal (the grid-compatibility check groups by (resolution, interval)). Every
    # key-addressed path must forward the key's interval so it acts on exactly the
    # keyed series.
    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Hour(1)
    horizon_count = 24
    name = "test"
    data_1h = SortedDict(
        initial_time => collect(1.0:24.0),
        initial_time + Dates.Hour(1) => collect(101.0:124.0),
    )
    data_2h = SortedDict(
        initial_time => collect(1001.0:1024.0),
        initial_time + Dates.Hour(2) => collect(2001.0:2024.0),
    )
    forecast_1h = IS.Deterministic(; data = data_1h, name = name, resolution = resolution)
    forecast_2h = IS.Deterministic(; data = data_2h, name = name, resolution = resolution)

    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    IS.add_time_series!(sys, component, forecast_1h)
    IS.add_time_series!(sys, component, forecast_2h)

    ts_keys = IS.list_time_series_metadata(component)
    @test length(ts_keys) == 2
    key_1h = only(filter(k -> IS.get_interval(k) == Dates.Hour(1), ts_keys))
    key_2h = only(filter(k -> IS.get_interval(k) == Dates.Hour(2), ts_keys))

    # Keyed reads resolve to the keyed series instead of failing as ambiguous.
    @test IS.get_interval(IS.get_time_series(component, key_1h)) == Dates.Hour(1)
    @test IS.get_time_series_values(component, key_1h)[1] == 1.0
    @test IS.get_time_series_values(component, key_2h)[1] == 1001.0
    @test IS.get_time_series_timestamps(component, key_2h)[1] == initial_time
    @test TimeSeries.values(IS.get_time_series_array(component, key_2h))[1] == 1001.0

    # The keyed content hash matches on the interval too, so each key resolves to
    # its own array instead of whichever catalog row happens to come first.
    hash_1h = IS.get_time_series_hash(component, key_1h)
    hash_2h = IS.get_time_series_hash(component, key_2h)
    @test hash_1h != hash_2h
    id = IS.get_id(component)
    @test IS.get_time_series_hashes(
        (component,),
        IS.Deterministic,
        name;
        interval = Dates.Hour(1),
    )[id] == hash_1h
    @test IS.get_time_series_hashes(
        (component,),
        IS.Deterministic,
        name;
        interval = Dates.Hour(2),
    )[id] == hash_2h

    # A keyed copy transfers both series.
    component2 = IS.TestComponent("Component2", 6)
    IS.add_component!(sys, component2)
    IS.copy_time_series!(component2, component)
    @test length(IS.list_time_series_metadata(component2)) == 2

    # A keyed removal removes only the keyed series.
    IS.remove_time_series!(sys, component, key_1h)
    remaining = IS.list_time_series_metadata(component)
    @test length(remaining) == 1
    @test IS.get_interval(only(remaining)) == Dates.Hour(2)
end

@testset "Test key-addressed access with a superset-features sibling" begin
    # Two series differing only in that one carries an extra feature are a legal
    # pair: the store's association identity hashes the whole feature set. A key
    # is a fully-resolved identity, so keyed paths must match the feature set
    # exactly — the by-name subset matching would call the pair ambiguous on read
    # and delete both on removal.
    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Hour(1)
    name = "test"
    mk(vals) = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(initial_time; length = length(vals), step = resolution), vals),
        name = name)

    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    key_subset = IS.add_time_series!(
        sys,
        component,
        mk(collect(1.0:24.0));
        features = Dict("scenario" => "a"),
    )
    key_superset = IS.add_time_series!(
        sys,
        component,
        mk(collect(101.0:124.0));
        features = Dict("scenario" => "a", "model" => "x"),
    )
    # Features live on the catalog row, not on the key.
    rows = IS.list_time_series_metadata(component)
    by_id = Dict(IS.get_association_id(r) => IS.get_features(r) for r in rows)
    @test by_id[IS.get_association_id(key_subset)] == Dict("scenario" => "a")
    @test by_id[IS.get_association_id(key_superset)] ==
          Dict("scenario" => "a", "model" => "x")

    # Keyed reads resolve exactly instead of throwing an ambiguity error.
    @test IS.get_time_series_values(component, key_subset)[1] == 1.0
    @test IS.get_time_series_values(component, key_superset)[1] == 101.0
    @test TimeSeries.values(IS.get_time_series_array(component, key_subset))[1] == 1.0
    @test TimeSeries.values(IS.get_time_series_array(component, key_superset))[1] == 101.0
    @test IS.get_time_series_timestamps(component, key_subset)[1] == initial_time
    @test IS.get_time_series_timestamps(component, key_superset)[1] == initial_time
    @test IS.get_time_series_values(component, key_subset; len = 2) == [1.0, 2.0]
    @test IS.get_time_series_values(
        component,
        key_superset;
        start_time = initial_time + resolution,
        len = 2,
    ) == [102.0, 103.0]

    # A keyed removal removes exactly the keyed series.
    IS.remove_time_series!(sys, component, key_subset)
    remaining = IS.list_time_series_metadata(component)
    @test length(remaining) == 1
    @test IS.get_features(only(remaining)) == Dict("scenario" => "a", "model" => "x")
    @test IS.get_time_series_values(component, only(remaining))[1] == 101.0

    # The removal is exact in the other direction too: removing the superset key
    # leaves the subset series alone.
    IS.add_time_series!(
        sys,
        component,
        mk(collect(1.0:24.0));
        features = Dict("scenario" => "a"),
    )
    IS.remove_time_series!(sys, component, key_superset)
    left = IS.list_time_series_metadata(component)
    @test length(left) == 1
    @test IS.get_features(only(left)) == Dict("scenario" => "a")

    # A key that names nothing stored is an error, not a silent no-op.
    @test_throws ArgumentError IS.remove_time_series!(sys, component, key_superset)

    # A stale key — its series was removed above — is the accessors' documented
    # ArgumentError, not the store's raw NotFoundError.
    @test_throws ArgumentError IS.get_time_series(component, key_superset)
    @test_throws ArgumentError IS.get_time_series_values(component, key_superset)
    @test_throws ArgumentError IS.get_time_series_array(component, key_superset)
    @test_throws ArgumentError IS.get_time_series_timestamps(component, key_superset)
end

@testset "Test has_time_series type and filter narrowing" begin
    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Hour(1)
    name = "test"
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    forecast = IS.Deterministic(;
        data = Dict(initial_time => ones(24), initial_time + resolution => ones(24)),
        name = name,
        resolution = resolution,
    )
    IS.add_time_series!(sys, component, forecast)

    # A parameterized concrete query type is normalized to its UnionAll and narrows
    # on that; it must not degrade to an unfiltered probe that answers true for the
    # wrong type. Only a `Deterministic` is stored so far, so this is false.
    @test IS.has_time_series(component, IS.SingleTimeSeries{Float64, 1}, name) == false
    @test IS.has_time_series(component, IS.SingleTimeSeries{Float64, 1}) == false
    @test IS.has_time_series(component, IS.Deterministic, name)
    @test IS.has_time_series(component, IS.Deterministic)

    # A `Union` query type matches each member's stored type, and only those. Unions
    # are not dispatchable, so this is the case a baked method table would miss.
    @test IS.has_time_series(component, Union{IS.Deterministic, IS.Probabilistic}, name)
    @test IS.has_time_series(component, Union{IS.Deterministic, IS.Probabilistic})
    @test IS.has_time_series(
        component, Union{IS.SingleTimeSeries, IS.Probabilistic}, name) == false

    # A parameterized concrete *inside* a `Union` is normalized member-wise, like a bare
    # one. Left un-normalized this answers false for every row, since no stored UnionAll
    # is a subtype of `SingleTimeSeries{Float64, 1}`.
    @test IS.has_time_series(
        component, Union{IS.Deterministic{Float64, 2}, IS.Probabilistic}, name)

    # The (owner, name) form must apply resolution/interval/feature filters
    # instead of silently dropping them.
    sts = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(initial_time; length = 24, step = resolution), collect(1.0:24.0)),
        name = "static")
    IS.add_time_series!(sys, component, sts; features = Dict("scenario" => "a"))
    @test IS.has_time_series(component, "static"; resolution = resolution)
    @test IS.has_time_series(component, "static"; resolution = Dates.Minute(5)) == false
    @test IS.has_time_series(component, "static"; features = Dict("scenario" => "a"))
    @test IS.has_time_series(component, "static"; features = Dict("scenario" => "b")) ==
          false
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        "static";
        resolution = resolution,
    )
    for operation in (
        () -> IS.get_time_series(
            IS.SingleTimeSeries, component, "static"; interval = resolution),
        () -> IS.get_time_series_key(
            IS.SingleTimeSeries, component, "static"; interval = resolution),
        () -> IS.list_time_series_metadata(
            component; time_series_type = IS.SingleTimeSeries, interval = resolution),
        () -> IS.has_time_series(
            component, IS.SingleTimeSeries, "static"; interval = resolution),
        () -> IS.get_time_series_hashes(
            (component,), IS.SingleTimeSeries, "static"; interval = resolution),
        () -> IS.remove_time_series!(
            sys, IS.SingleTimeSeries, component, "static"; interval = resolution),
        () -> IS.remove_time_series!(sys, IS.SingleTimeSeries; interval = resolution),
    )
        @test_throws ArgumentError operation()
    end

    # ...and the same query spelled as `typeof(ts)` answers identically: the catalog
    # does not key on the element type, so the parameters cannot select between arrays.
    @test IS.has_time_series(component, IS.SingleTimeSeries{Float64, 1}, "static")
    @test IS.has_time_series(component, typeof(sts), "static")

    # Every filter also works without a name — the name is one more optional narrowing,
    # not a precondition for the others.
    @test IS.has_time_series(component; resolution = resolution)
    @test IS.has_time_series(component; resolution = Dates.Minute(5)) == false
    @test IS.has_time_series(component; features = Dict("scenario" => "a"))
    @test IS.has_time_series(component; features = Dict("scenario" => "b")) == false
    @test IS.has_time_series(
        component, IS.SingleTimeSeries; features = Dict("scenario" => "a"))
    # ...and the type still narrows: only the static series carries `scenario`.
    @test IS.has_time_series(
        component, IS.Deterministic; features = Dict("scenario" => "a")) == false

    # The redesign's whole point is static `Bool` inference; the deleted
    # kwargs catch-all boxed its type filter as `Any` and broke this.
    @test Base.return_types(IS.has_time_series, (typeof(component),)) == [Bool]
    @test Base.return_types(IS.has_time_series, (typeof(component), String)) == [Bool]
    @test Base.return_types(
        IS.has_time_series, (typeof(component), Type{IS.Deterministic})) == [Bool]
    @test Base.return_types(
        IS.has_time_series,
        (typeof(component), Type{IS.SingleTimeSeries}, String),
    ) == [Bool]

    # An unnarrowed query must keep taking the cheaper owner-scoped probe: the route is
    # a dispatch, so the wrong method here is a silent ~40% regression, not a failure.
    mgr = IS.get_time_series_manager(component)
    fast = which(
        IS._has_time_series,
        (typeof(mgr), typeof(component), Type{IS.Deterministic},
            Nothing, Nothing, Nothing, Nothing),
    )
    for narrowed in (
        (String, Nothing, Nothing, Nothing),
        (Nothing, Dates.Hour, Nothing, Nothing),
        (Nothing, Nothing, Dates.Hour, Nothing),
        (Nothing, Nothing, Nothing, Dict{String, Any}),
    )
        @test which(
            IS._has_time_series,
            (typeof(mgr), typeof(component), Type{IS.Deterministic}, narrowed...),
        ) !== fast
    end

    # The legacy type-first spellings are gone, not silently forwarded.
    @test !hasmethod(IS.has_time_series, (Type{IS.SingleTimeSeries}, typeof(component)))
    @test !hasmethod(
        IS.has_time_series, (Type{IS.SingleTimeSeries}, typeof(component), String))

    # The query type is a required positional, not a defaulted one: the two type-less
    # shapes are their own methods, so reaching `name` never means passing a type first.
    @test length(methods(IS.has_time_series)) == 4
    for shape in (
        (typeof(component),),
        (typeof(component), String),
        (typeof(component), Type{IS.SingleTimeSeries}),
        (typeof(component), Type{IS.SingleTimeSeries}, String),
    )
        @test hasmethod(IS.has_time_series, shape)
    end
end

@testset "Test add forecast with irregular resolution and interval" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    resolution = Dates.Month(1)
    horizon_count = 12
    interval = Dates.Month(2)
    t1 = Dates.DateTime("2020-01-01")
    t2 = t1 + interval
    t3 = t2 + interval

    one_dim_data = Dict(
        t1 => TimeSeries.TimeArray(
            range(t1; length = horizon_count, step = resolution),
            rand(horizon_count),
        ),
        t2 => TimeSeries.TimeArray(
            range(t2; length = horizon_count, step = resolution),
            rand(horizon_count),
        ),
        t3 => TimeSeries.TimeArray(
            range(t3; length = horizon_count, step = resolution),
            rand(horizon_count),
        ),
    )
    two_dim_data = SortedDict(
        t1 => TimeSeries.TimeArray(
            range(t1; length = horizon_count, step = resolution),
            rand(horizon_count, 99),
        ),
        t2 => TimeSeries.TimeArray(
            range(t2; length = horizon_count, step = resolution),
            rand(horizon_count, 99),
        ),
        t3 => TimeSeries.TimeArray(
            range(t2; length = horizon_count, step = resolution),
            rand(horizon_count, 99),
        ),
    )

    for with_resolution in (false, true), with_interval in (false, true)
        name = "test_$(with_resolution)_$(with_interval)"
        kwargs = Dict{Symbol, Any}()
        if with_resolution
            kwargs[:resolution] = resolution
        end
        if with_interval
            kwargs[:interval] = interval
        end
        if with_resolution && with_interval
            deterministic = IS.Deterministic(name, one_dim_data; kwargs...)
            probabilistic =
                IS.Probabilistic(
                    name,
                    two_dim_data,
                    collect(range(0.01, 0.99; length = 99));
                    kwargs...,
                )
            scenarios = IS.Scenarios(name, two_dim_data; kwargs...)
            for forecast in (deterministic, probabilistic, scenarios)
                IS.add_time_series!(sys, component, forecast)
            end
        elseif with_resolution && !with_interval
            deterministic = IS.Deterministic(name, one_dim_data; kwargs...)
            probabilistic = IS.Probabilistic(name, two_dim_data, rand(99); kwargs...)
            scenarios = IS.Scenarios(name, two_dim_data; kwargs...)
        else
            @test_throws IS.ConflictingInputsError IS.Deterministic(
                name,
                one_dim_data;
                kwargs...,
            )
            @test_throws IS.ConflictingInputsError IS.Probabilistic(
                name,
                two_dim_data,
                rand(99);
                kwargs...,
            )
            @test_throws IS.ConflictingInputsError IS.Scenarios(
                name,
                two_dim_data;
                kwargs...,
            )
        end
    end
end

@testset "Test add Deterministic with different resolutions" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution1 = Dates.Minute(5)
    other_time1 = initial_time + resolution1
    horizon_count = 24
    resolution2 = Dates.Minute(10)
    other_time2 = initial_time + resolution2
    horizon_count2 = 12

    name1 = "test1"
    data1 = SortedDict(
        initial_time => rand(horizon_count),
        other_time1 => rand(horizon_count),
    )
    name2 = "test2"
    data2 = SortedDict(
        initial_time => rand(horizon_count2),
        other_time2 => rand(horizon_count2),
    )

    forecast1 = IS.Deterministic(; data = data1, name = name1, resolution = resolution1)
    forecast2 = IS.Deterministic(; data = data2, name = name2, resolution = resolution2)
    key1 = IS.add_time_series!(sys, component, forecast1)
    key2 = IS.add_time_series!(sys, component, forecast2)
    # A key is its id; the horizon is a column of the catalog row.
    horizon_of(name) =
        IS.get_horizon(only(IS.list_time_series_metadata(component; name = name)))
    @test horizon_of(name1) == horizon_count * resolution1
    @test horizon_of(name2) == horizon_count2 * resolution2

    resolution3 = Dates.Minute(11)
    other_time3 = initial_time + resolution3
    horizon_count3 = 13
    name3 = "test3"
    data3 = SortedDict(
        initial_time => rand(horizon_count3),
        other_time3 => rand(horizon_count3),
    )
    forecast3 = IS.Deterministic(; data = data3, name = name3, resolution = resolution3)
    key3 = IS.add_time_series!(sys, component, forecast3)
    @test horizon_of(name3) == horizon_count3 * resolution3
end

@testset "Test add Deterministic Cost Timeseries" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    linear_cost = repeat([IS.LinearFunctionData(3.14, 1.23)], 24)
    data_linear = SortedDict(initial_time => linear_cost, other_time => linear_cost)
    polynomial_cost = repeat([IS.QuadraticFunctionData(999.0, 1.0, 0.5)], 24)
    data_polynomial =
        SortedDict(initial_time => polynomial_cost, other_time => polynomial_cost)
    pwl_cost = repeat([IS.PiecewiseLinearData(repeat([(999.0, 1.0)], 5))], 24)
    data_pwl = SortedDict(initial_time => pwl_cost, other_time => pwl_cost)
    for d in [data_linear, data_polynomial, data_pwl]
        @testset "Add deterministic from $(typeof(d))" begin
            sys = IS.SystemData()
            component_name = "Component1"
            component = IS.TestComponent(component_name, 5)
            IS.add_component!(sys, component)
            forecast = IS.Deterministic(name, d, resolution)
            @test IS.get_initial_timestamp(forecast) == initial_time
            IS.add_time_series!(sys, component, forecast)
            @test IS.has_time_series(component)
        end
    end

    data_ts_linear = Dict(
        initial_time => TimeSeries.TimeArray(
            range(initial_time; length = horizon_count, step = resolution),
            linear_cost,
        ),
        other_time => TimeSeries.TimeArray(
            range(other_time; length = horizon_count, step = resolution),
            linear_cost,
        ),
    )
    data_ts_polynomial = Dict(
        initial_time => TimeSeries.TimeArray(
            range(initial_time; length = horizon_count, step = resolution),
            polynomial_cost,
        ),
        other_time => TimeSeries.TimeArray(
            range(other_time; length = horizon_count, step = resolution),
            polynomial_cost,
        ),
    )
    data_ts_pwl = Dict(
        initial_time => TimeSeries.TimeArray(
            range(initial_time; length = horizon_count, step = resolution),
            pwl_cost,
        ),
        other_time => TimeSeries.TimeArray(
            range(other_time; length = horizon_count, step = resolution),
            pwl_cost,
        ),
    )
    for d in [data_ts_linear, data_ts_polynomial, data_ts_pwl]
        @testset "Add deterministic from $(typeof(d))" begin
            sys = IS.SystemData()
            component_name = "Component1"
            component = IS.TestComponent(component_name, 5)
            IS.add_component!(sys, component)
            forecast = IS.Deterministic(name, d)
            @test IS.get_initial_timestamp(forecast) == initial_time
            IS.add_time_series!(sys, component, forecast)
            @test IS.has_time_series(component)
        end
    end
end

@testset "Test add Probabilistic" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    data_vec =
        Dict(initial_time => ones(horizon_count, 99), other_time => ones(horizon_count, 99))
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    forecast = IS.Probabilistic(
        name,
        data_vec,
        collect(range(0.01, 0.99; length = 99)),
        resolution,
    )
    IS.add_time_series!(sys, component, forecast)
    @test IS.has_time_series(component)
    @test IS.get_initial_timestamp(forecast) == initial_time
    forecast_retrieved =
        IS.get_time_series(
            IS.Probabilistic,
            component,
            "test";
            start_time = initial_time,
        )
    @test IS.get_initial_timestamp(forecast_retrieved) == initial_time

    data_ts = Dict(
        initial_time => TimeSeries.TimeArray(
            range(initial_time; length = horizon_count, step = resolution),
            ones(horizon_count, 99),
        ),
        other_time => TimeSeries.TimeArray(
            range(other_time; length = horizon_count, step = resolution),
            ones(horizon_count, 99),
        ),
    )
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    forecast = IS.Probabilistic(name, data_ts, collect(range(0.01, 0.99; length = 99)))
    IS.add_time_series!(sys, component, forecast)
    @test IS.has_time_series(component)
    @test IS.get_initial_timestamp(forecast) == initial_time
end

@testset "Test add Scenarios" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    data_vec =
        Dict(initial_time => ones(horizon_count, 99), other_time => ones(horizon_count, 99))
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    forecast = IS.Scenarios(name, data_vec, resolution)
    IS.add_time_series!(sys, component, forecast)
    @test IS.has_time_series(component)
    @test IS.get_initial_timestamp(forecast) == initial_time
    forecast_retrieved =
        IS.get_time_series(IS.Scenarios, component, "test"; start_time = initial_time)
    @test IS.get_initial_timestamp(forecast_retrieved) == initial_time

    data_ts = Dict(
        initial_time => TimeSeries.TimeArray(
            range(initial_time; length = horizon_count, step = resolution),
            ones(horizon_count, 2),
        ),
        other_time => TimeSeries.TimeArray(
            range(other_time; length = horizon_count, step = resolution),
            ones(horizon_count, 2),
        ),
    )
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    forecast = IS.Scenarios(name, data_ts)
    IS.add_time_series!(sys, component, forecast)
    @test IS.has_time_series(component)
    @test IS.get_initial_timestamp(forecast) == initial_time
end

function _test_add_single_time_series_helper(component, initial_time)
    ts1 = IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        "test_c";
        start_time = initial_time,
        len = 12,
    )
    @test length(IS.get_data(ts1)) == 12
    ts2 = IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        "test_c";
        start_time = initial_time + Dates.Day(1),
        len = 12,
    )
    @test length(IS.get_data(ts2)) == 12
    ts3 = IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        "test_c";
        start_time = initial_time + Dates.Day(1),
    )
    @test length(IS.get_data(ts3)) == 341
end

@testset "Test add SingleTimeSeries" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    data = TimeSeries.TimeArray(
        range(initial_time; length = 365, step = resolution),
        ones(365),
    )
    ts_name = "test_c"
    data = IS.SingleTimeSeries(; data = data, name = ts_name)
    IS.add_time_series!(sys, component, data)

    _test_add_single_time_series_helper(component, initial_time)

    #Throws errors
    @test_throws ArgumentError IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        "test_c";
        start_time = initial_time,
        len = 1200,
    )
    @test_throws ArgumentError IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        "test_c";
        start_time = initial_time - Dates.Day(10),
        len = 12,
    )

    # Irregular timestamps with an inferred (regular) resolution are now rejected
    # at construction: a SingleTimeSeries stores only (initial_timestamp,
    # resolution, data) and is regular by contract, so regularity is validated
    # against the original timestamps while they are still available.
    @test_throws IS.ConflictingInputsError IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            [
                Dates.DateTime(2020, 1, 1),
                Dates.DateTime(2020, 1, 2),
                Dates.DateTime(2020, 1, 4),
            ],
            [1.0, 2.0, 3.0],
        ),
        name = "test",
    )

    # As of PSY 4.0, multiple resolutions are supported.
    data = TimeSeries.TimeArray(
        range(initial_time; length = 365, step = Dates.Minute(5)),
        ones(365),
    )
    data = IS.SingleTimeSeries(; data = data, name = "test_d")
    IS.add_time_series!(sys, component, data)
end

@testset "Test add SingleTimeSeries with irregular resolution." begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Month(1)

    data = TimeSeries.TimeArray(range(initial_time; length = 12, step = resolution), 1:12)
    ts_name = "ts"

    # resolution must be passed for irregular time series; otherwise the inferred
    # regular resolution conflicts with the calendar spacing and is rejected at
    # construction.
    @test_throws IS.ConflictingInputsError IS.SingleTimeSeries(;
        data = data,
        name = ts_name,
    )

    ts1 = IS.SingleTimeSeries(; data = data, name = ts_name, resolution = resolution)
    IS.add_time_series!(sys, component, ts1)

    ts2_full = IS.get_time_series(IS.SingleTimeSeries, component, ts_name)
    @test IS.get_data(ts2_full) == IS.get_data(ts1)
end

@testset "Test SingleTimeSeries {T, N} accessors" begin
    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Hour(1)

    # N = 1, Float64: get_array returns the raw Array, get_time_array rebuilds the
    # TimeArray with the correct timestamps, and get_data aliases get_time_array.
    vals = collect(1.0:24.0)
    ts = IS.SingleTimeSeries("scalar", initial_time, resolution, vals)
    @test typeof(ts) === IS.SingleTimeSeries{Float64, 1}
    @test IS.get_array(ts) === ts.data
    @test IS.get_array(ts) == vals
    @test IS.get_data_type(ts) == "Float64"
    @test IS.get_initial_timestamp(ts) == initial_time
    @test length(ts) == 24
    ta = IS.get_time_array(ts)
    @test TimeSeries.values(ta) == vals
    @test TimeSeries.timestamp(ta) ==
          collect(range(initial_time; step = resolution, length = 24))
    @test IS.get_data(ts) == ta  # get_data is the get_time_array alias

    # Non-Float64 dtype is preserved through {T, N}.
    its = IS.SingleTimeSeries("ints", initial_time, resolution, Int64[1, 2, 3, 4])
    @test typeof(its) === IS.SingleTimeSeries{Int64, 1}
    @test IS.get_data_type(its) == "Int64"
    @test eltype(IS.get_array(its)) == Int64

    # N = 2 (matrix-valued): get_array keeps the rank; get_time_array reproduces a
    # matrix-valued TimeArray.
    mat = reshape(collect(1.0:8.0), 4, 2)
    mts = IS.SingleTimeSeries("matrix", initial_time, resolution, mat)
    @test typeof(mts) === IS.SingleTimeSeries{Float64, 2}
    @test IS.get_array(mts) == mat
    mta = IS.get_time_array(mts)
    @test TimeSeries.values(mta) == mat
    @test TimeSeries.timestamp(mta)[1] == initial_time

    # N > 2 has no TimeArray representation: get_time_array errors, get_array works.
    cube = reshape(collect(1.0:24.0), 4, 2, 3)
    cts = IS.SingleTimeSeries("cube", initial_time, resolution, cube)
    @test typeof(cts) === IS.SingleTimeSeries{Float64, 3}
    @test IS.get_array(cts) == cube
    @test_throws ArgumentError IS.get_time_array(cts)

    # Function-data (non-numeric T, N = 1) round-trips through the accessors.
    fd = [IS.LinearFunctionData(Float64(i), Float64(i + 1)) for i in 1:5]
    fts = IS.SingleTimeSeries("fd", initial_time, resolution, fd)
    @test typeof(fts) === IS.SingleTimeSeries{IS.LinearFunctionData, 1}
    @test IS.get_data_type(fts) == string(IS.LinearFunctionData)
    @test IS.get_array(fts) == fd
    @test TimeSeries.values(IS.get_time_array(fts)) == fd

    # Slicing/truncation ops keep {T, N} and the right timestamps.
    @test IS.get_array(IS.head(ts, 3)) == vals[1:3]
    @test IS.get_initial_timestamp(IS.head(ts, 3)) == initial_time
    @test IS.get_array(IS.tail(ts, 2)) == vals[(end - 1):end]
    @test IS.get_initial_timestamp(IS.tail(ts, 2)) == initial_time + resolution * 22
    @test IS.get_array(IS.from(ts, initial_time + resolution * 2))[1] == vals[3]
    @test IS.get_array(IS.to(ts, initial_time + resolution * 2)) == vals[1:3]

    # The (src, name) copy constructor reuses the data with a new name.
    renamed = IS.SingleTimeSeries(ts, "renamed")
    @test IS.get_name(renamed) == "renamed"
    @test IS.get_array(renamed) == vals
    @test typeof(renamed) === IS.SingleTimeSeries{Float64, 1}
end

@testset "Test forecast {T, N} parameters" begin
    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Hour(1)

    # Deterministic windows are vectors -> N = 1; element type drives T.
    det_data = SortedDict(
        initial_time => [1.0, 2.0],
        initial_time + resolution => [3.0, 4.0],
    )
    det = IS.Deterministic("d", det_data, resolution, resolution)
    @test typeof(det) === IS.Deterministic{Float64, 1}
    @test typeof(IS.Deterministic(det, "d2")) === IS.Deterministic{Float64, 1}

    # Probabilistic / Scenarios windows are matrices -> N = 2.
    mat = reshape(collect(1.0:6.0), 3, 2)
    prob = IS.Probabilistic(;
        name = "p",
        data = SortedDict(initial_time => mat),
        resolution = resolution,
        percentiles = [0.1, 0.9],
    )
    @test typeof(prob) === IS.Probabilistic{Float64, 2}

    scen = IS.Scenarios(;
        name = "s",
        data = SortedDict(initial_time => mat),
        scenario_count = 2,
        resolution = resolution,
    )
    @test typeof(scen) === IS.Scenarios{Float64, 2}
end

@testset "Test add SingleTimeSeries with features" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    data = TimeSeries.TimeArray(
        range(initial_time; length = 365, step = resolution),
        rand(365),
    )
    ts_name = "test_c"
    ts = IS.SingleTimeSeries(; data = data, name = ts_name)
    @test_throws MethodError IS.add_time_series!(sys, component, ts; scenaro = "low")
    @test_throws TypeError IS.add_time_series!(
        sys,
        component,
        ts;
        features = (scenario = "low",),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "model_year" => "2030"),
    )
    # get_time_series with partial query works if there is only 1.
    @test IS.get_data(IS.get_time_series(IS.SingleTimeSeries, component, ts_name)) == data
    @test IS.get_data(
        IS.get_time_series(
            IS.SingleTimeSeries,
            component,
            ts_name;
            features = Dict("scenario" => "low"),
        ),
    ) == data
    @test IS.get_data(
        IS.get_time_series(
            IS.SingleTimeSeries,
            component,
            ts_name;
            features = Dict("scenario" => "low", "model_year" => "2030"),
        ),
    ) == data
    @test IS.get_time_series_values(
        IS.SingleTimeSeries,
        component,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => "2030"),
    ) == TimeSeries.values(data)
    @test IS.get_time_series_timestamps(
        IS.SingleTimeSeries,
        component,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => "2030"),
    ) == TimeSeries.timestamp(data)

    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "high", "model_year" => "2030"),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "model_year" => "2035"),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "high", "model_year" => "2035"),
    )

    @test_throws ArgumentError IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        ts_name,
    )
    @test_throws ArgumentError IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        ts_name,
        features = Dict("scenario" => "low"),
    )
    @test IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => "2035"),
    ) isa IS.SingleTimeSeries
    @test IS.has_time_series(component, IS.SingleTimeSeries)
    @test IS.has_time_series(component, IS.SingleTimeSeries, ts_name)
    @test IS.has_time_series(component, ts_name)
    @test IS.has_time_series(component, ts_name; resolution = resolution)
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("scenario" => "low"),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name,
        resolution = resolution,
        features = Dict("scenario" => "low"),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name,
        features = Dict("model_year" => "2030", "scenario" => "low"),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name,
        features = Dict("model_year" => "2030", "scenario" => "low"),
    )
    @test !IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("model_year" => "2060", "scenario" => "low"),
    )
    @test length(IS.list_time_series_metadata(component)) == 4
    @test IS.get_time_series_type(IS.list_time_series_metadata(component)[1]) <:
          IS.SingleTimeSeries
    @test length(IS.list_time_series_metadata(component)) == 4
    for key in IS.list_time_series_metadata(component)
        @test IS.get_data(IS.get_time_series(component, key)) == data
    end
    IS.remove_time_series!(sys, IS.SingleTimeSeries)
    @test isempty(IS.list_time_series_metadata(component))
    @test IS.get_num_time_series(sys) == 0
end

@testset "Test add with features with mixed types" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    data = TimeSeries.TimeArray(
        range(initial_time; length = 365, step = resolution),
        rand(365),
    )
    ts_name = "test"
    ts = IS.SingleTimeSeries(; data = data, name = ts_name)
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "model_year" => "2030"),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => "2030"),
    )
    @test !IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => 2030),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "model_year" => 2030),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => 2030),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "model_year" => 2035),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => 2035),
    )
    @test !IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => "2035"),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "model_year" => "2035"),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => "2035"),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "some_condition" => true),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("some_condition" => true),
    )
    @test !IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("some_condition" => "true"),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "some_condition" => "false"),
    )
    @test !IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("some_condition" => false),
    )
    IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "some_condition" => false),
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        features = Dict("some_condition" => false),
    )
    @test_throws ArgumentError IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => Dict("key" => "val")),
    )
    # Duplicate features in different order.
    @test_throws ArgumentError IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("scenario" => "low", "model_year" => "2035"),
    )
    @test_throws ArgumentError IS.add_time_series!(
        sys,
        component,
        ts;
        features = Dict("model_year" => "2035", "scenario" => "low"),
    )
end

@testset "Test add Deterministic with features" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    other_time = initial_time + resolution
    ts_name = "test"
    horizon_count = 24
    data =
        SortedDict(initial_time => rand(horizon_count), other_time => rand(horizon_count))

    forecast = IS.Deterministic(; data = data, name = ts_name, resolution = resolution)
    IS.add_time_series!(
        sys,
        component,
        forecast;
        features = Dict("scenario" => "low", "model_year" => "2030"),
    )
    IS.add_time_series!(
        sys,
        component,
        forecast;
        features = Dict("scenario" => "high", "model_year" => "2030"),
    )
    IS.add_time_series!(
        sys,
        component,
        forecast;
        features = Dict("scenario" => "low", "model_year" => "2035"),
    )
    IS.add_time_series!(
        sys,
        component,
        forecast;
        features = Dict("scenario" => "high", "model_year" => "2035"),
    )

    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        ts_name,
    )
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        ts_name,
        features = Dict("scenario" => "low"),
    )
    @test IS.get_time_series(
        IS.Deterministic,
        component,
        ts_name;
        features = Dict("scenario" => "low", "model_year" => "2035"),
    ) isa IS.Deterministic
    @test length(IS.list_time_series_metadata(component)) == 4
    @test length(
        IS.list_time_series_metadata(component; time_series_type = IS.Deterministic),
    ) == 4
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.Deterministic,
            name = ts_name,
        ),
    ) == 4
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.Deterministic,
            name = ts_name,
            features = Dict("scenario" => "low"),
        ),
    ) == 2
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.Deterministic,
            name = ts_name,
            features = Dict("scenario" => "low", "model_year" => "2035"),
        ),
    ) == 1
    @test IS.list_time_series_metadata(
        component;
        time_series_type = IS.Deterministic,
        name = ts_name,
        features = Dict("scenario" => "low", "model_year" => "2035"),
    )[1].features["model_year"] == "2035"
    @test length(IS.list_time_series_metadata(component)) == 4
    @test IS.get_time_series_type(IS.list_time_series_metadata(component)[1]) <:
          IS.Deterministic

    IS.remove_time_series!(
        sys,
        IS.Deterministic,
        component,
        ts_name;
        features = Dict("scenario" => "low"),
    )
    @test length(
        IS.list_time_series_metadata(component; time_series_type = IS.Deterministic),
    ) == 2
    for metadata in
        IS.list_time_series_metadata(component; time_series_type = IS.Deterministic)
        @test metadata.features["scenario"] == "high"
    end
    IS.remove_time_series!(sys, IS.Deterministic, component, ts_name)
    @test isempty(IS.list_time_series_metadata(component))
end

@testset "Test Deterministic with a wrapped SingleTimeSeries" begin
    # for in_memory in (true, false)
    for in_memory in (true,)
        sys = IS.SystemData(; time_series_in_memory = in_memory)

        # This is allowed when there are no time series.
        IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            Dates.Hour(24),
            Dates.Hour(24),
        )

        component = IS.TestComponent("Component1", 5)
        IS.add_component!(sys, component)

        resolution = Dates.Minute(5)
        dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:05:00")
        data = collect(1:length(dates))
        ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
        name = "val"
        ts = IS.SingleTimeSeries(name, ta)
        IS.add_time_series!(sys, component, ts)
        horizon_count = 6
        horizon = horizon_count * resolution
        verify_show(sys)

        # Create a Deterministic as a bystander.
        forecast_count = 46
        fdata = SortedDict{Dates.DateTime, Vector{Float64}}()
        for i in 1:forecast_count
            fdata[dates[i]] = ones(horizon_count)
        end
        bystander =
            IS.Deterministic(;
                data = fdata,
                name = "bystander",
                resolution = resolution,
            )
        IS.add_time_series!(sys, component, bystander)

        counts = IS.get_time_series_counts(sys)
        @test counts.components_with_time_series == 1
        @test counts.supplemental_attributes_with_time_series == 0
        @test counts.static_time_series_count == 1
        @test counts.forecast_count == 1

        # This interval is greater than the max possible.
        @test_throws IS.ConflictingInputsError IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            horizon,
            Dates.Hour(100),
        )
        interval = Dates.Minute(30)
        IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            horizon,
            interval,
        )
        verify_show(sys)

        counts = IS.get_time_series_counts(sys)
        @test counts.components_with_time_series == 1
        @test counts.supplemental_attributes_with_time_series == 0
        @test counts.static_time_series_count == 1
        @test counts.forecast_count == 2

        # The original should still be readable.
        single_vals = IS.get_time_series_values(IS.SingleTimeSeries, component, name)
        @test single_vals == data

        @test IS.get_time_series(IS.Deterministic, component, "bystander") isa
              IS.Deterministic

        # Get the transformed forecast.
        forecast = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, name)
        @test IS.get_horizon(forecast) == horizon
        @test IS.get_interval(forecast) == interval
        window = IS.get_window(forecast, dates[1])
        @test window isa TimeSeries.TimeArray
        @test TimeSeries.timestamp(window) == TimeSeries.timestamp(ta[1:horizon_count])
        @test TimeSeries.values(window) == TimeSeries.values(ta[1:horizon_count])

        windows = collect(IS.iterate_windows(forecast))
        # Note that there is an extra 5 minutes being truncated.
        exp_length = Dates.Hour(dates[end - 1] - first(dates)).value * 2
        @test length(windows) == exp_length
        last_initial_time = dates[end - 1] - interval
        last_it_index = length(dates) - 1 - Int(Dates.Minute(interval) / resolution)
        @test last_initial_time == dates[last_it_index]
        last_val_index = last_it_index + horizon_count - 1
        @test TimeSeries.values(windows[exp_length]) ==
              data[last_it_index:last_val_index]

        # Do the same thing but pass Deterministic instead.
        forecast = IS.get_time_series(IS.Deterministic, component, name)
        window = IS.get_window(forecast, dates[1])
        @test window isa TimeSeries.TimeArray
        @test TimeSeries.timestamp(window) == TimeSeries.timestamp(ta[1:horizon_count])
        @test TimeSeries.values(window) == TimeSeries.values(ta[1:horizon_count])

        # Verify that get_time_series_multiple works with these types.
        forecasts = collect(IS.get_time_series_multiple(sys))
        @test length(forecasts) == 3
        forecasts = collect(IS.get_time_series_multiple(sys; type = IS.Deterministic))
        @test length(forecasts) == 2
        forecasts =
            collect(
                IS.get_time_series_multiple(
                    sys;
                    type = IS.DeterministicSingleTimeSeries,
                ),
            )
        @test length(forecasts) == 1
        # A DeterministicSingleTimeSeries is an internal storage type; reads
        # materialize it into a regular Deterministic.
        @test _is_deterministic(forecasts[1])

        # Must start on a window.
        @test_throws ArgumentError IS.get_time_series(
            IS.Deterministic,
            component,
            name;
            start_time = dates[2],
        )
        # A DST-backed read truncates each window to its first `len` steps.
        truncated = IS.get_time_series(
            IS.Deterministic,
            component,
            name;
            len = horizon_count - 1,
        )
        trunc_window = IS.get_window(truncated, dates[1])
        @test length(TimeSeries.values(trunc_window)) == horizon_count - 1
        @test TimeSeries.values(trunc_window) == data[1:(horizon_count - 1)]
        # Already stored.
        @test IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            horizon,
            interval,
        ) === nothing
        # Bad horizon
        @test_throws IS.ConflictingInputsError IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            1000 * resolution, # horizon is longer than single time series
            interval,
        )

        # The next test is not compatible with the bystander.
        IS.remove_time_series!(sys, IS.Deterministic, component, "bystander")

        # Good but different horizon count
        @test IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            12 * resolution,
            interval,
        ) === nothing

        # Good but different interval
        @test IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            2 * resolution,
            Dates.Minute(10),
        ) === nothing

        # Bad interval
        @test_throws IS.ConflictingInputsError IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            horizon,
            resolution * (horizon_count + 1),
        )

        # Multiple resolutions is not supported yet
        resolution2 = Dates.Hour(1)
        dates = create_dates("2020-01-01T00:00:00", resolution2, "2020-01-02T00:00:00")
        data = collect(1:length(dates))
        ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
        name = "val2"
        ts = IS.SingleTimeSeries(name, ta)
        IS.add_time_series!(sys, component, ts)
        horizon_count = 24
        horizon = horizon_count * resolution
        @test_throws IS.ConflictingInputsError IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            horizon,
            resolution2 * (horizon_count + 1),
        )

        # Ensure that attempted removal of nonexistent types works fine
        counts = IS.get_time_series_counts(sys)
        IS.remove_time_series!(sys, IS.Probabilistic)
        @test counts === IS.get_time_series_counts(sys)
    end
end

function _create_multi_resolution_horizon_count_system()
    resolution1 = Dates.Minute(5)
    resolution2 = Dates.Minute(10)
    horizon = 6 * resolution2
    interval = Dates.Minute(30)
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    dates1 = create_dates("2020-01-01T00:00:00", resolution1, "2020-01-01T23:00:00")
    data1 = rand(length(dates1))
    ta1 = TimeSeries.TimeArray(dates1, data1, [IS.get_name(component)])
    name1 = "val1"
    ts1 = IS.SingleTimeSeries(name1, ta1)

    dates2 = create_dates("2020-01-01T00:00:00", resolution2, "2020-01-01T23:10:00")
    data2 = rand(length(dates2))
    ta2 = TimeSeries.TimeArray(dates2, data2, [IS.get_name(component)])
    name2 = "val2"
    ts2 = IS.SingleTimeSeries(name2, ta2)

    IS.add_time_series!(sys, component, ts1)
    IS.add_time_series!(sys, component, ts2)

    attr = IS.TestSupplemental(; value = 3.0)
    IS.add_supplemental_attribute!(sys, component, attr)
    resolution_sa = Dates.Hour(1)
    dates_sa = create_dates("2021-01-01T00:00:00", resolution_sa, "2021-01-01T23:00:00")
    data_sa = rand(length(dates_sa))
    ta_sa = TimeSeries.TimeArray(dates_sa, data_sa, [IS.get_name(component)])
    name_sa = "val_sa"
    ts_sa = IS.SingleTimeSeries(name_sa, ta_sa)
    IS.add_time_series!(sys, attr, ts_sa)

    return sys, component, attr, resolution1, resolution2, horizon, interval
end

@testset "Test multi-DTS with mixed resolutions valid" begin
    sys, component, attr, resolution1, resolution2, horizon, interval =
        _create_multi_resolution_horizon_count_system()
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )
    ts1b = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, "val1")
    @test IS.get_horizon(ts1b) == horizon
    @test IS.get_horizon_count(ts1b) == horizon ÷ resolution1
    ts2b = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, "val2")
    @test IS.get_horizon(ts2b) == horizon
    @test IS.get_horizon_count(ts2b) == horizon ÷ resolution2
    @test !IS.has_time_series(attr, IS.DeterministicSingleTimeSeries)
end

@testset "Test multi-DTS with mixed resolutions invalid resolution" begin
    sys, component, attr, resolution1, resolution2, horizon, interval =
        _create_multi_resolution_horizon_count_system()
    resolution3 = Dates.Minute(13)
    dates3 = create_dates("2020-01-01T00:00:00", resolution3, "2020-01-01T23:00:00")
    data3 = rand(length(dates3))
    ta3 = TimeSeries.TimeArray(dates3, data3, [IS.get_name(component)])
    name3 = "val3"
    ts3 = IS.SingleTimeSeries(name3, ta3)
    IS.add_time_series!(sys, component, ts3)
    @test_throws "not evenly divisible" IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )
    @test !IS.has_time_series(component, IS.DeterministicSingleTimeSeries)
    @test !IS.has_time_series(attr, IS.DeterministicSingleTimeSeries)
end

@testset "Test multi-DTS with mixed resolutions invalid window count" begin
    sys, component, attr, resolution1, resolution2, horizon, interval =
        _create_multi_resolution_horizon_count_system()
    resolution3 = Dates.Minute(10)
    dates3 = create_dates("2020-01-01T00:00:00", resolution3, "2020-01-02T00:00:00")
    data3 = rand(length(dates3))
    ta3 = TimeSeries.TimeArray(dates3, data3, [IS.get_name(component)])
    name3 = "val3"
    ts3 = IS.SingleTimeSeries(name3, ta3)
    IS.add_time_series!(sys, component, ts3)
    # Two series at one resolution with different lengths. The store diagnoses
    # this as the divergent static grid it is, rather than as the differing
    # window counts that follow from it.
    @test_throws "more than one (initial_timestamp, length)" IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )
    @test !IS.has_time_series(component, IS.DeterministicSingleTimeSeries)
    @test !IS.has_time_series(attr, IS.DeterministicSingleTimeSeries)
end

@testset "Test multi-DTS with mixed resolutions invalid initial timestamp" begin
    sys, component, attr, resolution1, resolution2, horizon, interval =
        _create_multi_resolution_horizon_count_system()
    resolution3 = Dates.Minute(10)
    dates3 = create_dates("2020-01-01T01:00:00", resolution3, "2020-01-02T00:10:00")
    data3 = rand(length(dates3))
    ta3 = TimeSeries.TimeArray(dates3, data3, [IS.get_name(component)])
    name3 = "val3"
    ts3 = IS.SingleTimeSeries(name3, ta3)
    IS.add_time_series!(sys, component, ts3)
    # Same class as the window-count case above: one resolution, two grids.
    @test_throws "more than one (initial_timestamp, length)" IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )
    !IS.has_time_series(component, IS.DeterministicSingleTimeSeries)
    @test !IS.has_time_series(attr, IS.DeterministicSingleTimeSeries)
end

@testset "Test multiple transform_single_time_series! calls with different resolutions" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    # Add two SingleTimeSeries with different resolutions.
    resolution1 = Dates.Minute(5)
    dates1 = create_dates("2020-01-01T00:00:00", resolution1, "2020-01-01T23:00:00")
    ta1 = TimeSeries.TimeArray(dates1, rand(length(dates1)), [IS.get_name(component)])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("val1", ta1))

    resolution2 = Dates.Minute(10)
    dates2 = create_dates("2020-01-01T00:00:00", resolution2, "2020-01-01T23:00:00")
    ta2 = TimeSeries.TimeArray(dates2, rand(length(dates2)), [IS.get_name(component)])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("val2", ta2))

    horizon = Dates.Hour(1)
    interval = Dates.Minute(30)

    # Transform only the 5-minute resolution series.
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval;
        resolution = resolution1,
        delete_existing = false,
    )

    # Second call for the 10-minute resolution series should succeed.
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval;
        resolution = resolution2,
        delete_existing = false,
    )

    # Both sets should coexist.
    all_metadata = collect(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.DeterministicSingleTimeSeries,
        ),
    )
    @test length(all_metadata) == 2
end

@testset "Test transform_single_time_series! idempotent with same parameters" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Minute(5)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:00:00")
    data = rand(length(dates))
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    ts = IS.SingleTimeSeries("val1", ta)
    IS.add_time_series!(sys, component, ts)

    horizon = Dates.Hour(1)
    interval = Dates.Minute(30)
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval;
        delete_existing = false,
    )

    # Same call again should be idempotent (skip existing).
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval;
        delete_existing = false,
    )

    all_metadata = collect(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.DeterministicSingleTimeSeries,
        ),
    )
    @test length(all_metadata) == 1
end

@testset "Test transform_single_time_series! single window normalizes the interval" begin
    # A horizon that spans the whole series leaves no room for a second window,
    # so an interval equal to the horizon means "one window" and is stored as a
    # zero interval — the form IS looks the view up by. The store detects the
    # case and reports it; IS turns that into the warning.
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:00:00")
    data = rand(length(dates))
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("val1", ta))

    horizon = resolution * length(dates)
    @test_logs (:warn, r"only one forecast window") IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        horizon,
    )

    forecast = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, "val1")
    @test IS.get_count(forecast) == 1
    @test IS.get_interval(forecast) == Dates.Second(0)
    @test IS.get_horizon(forecast) == horizon
end

@testset "Test transform_single_time_series! warns when there is nothing to transform" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    IS.add_component!(sys, IS.TestComponent("Component1", 5))
    @test_logs (:warn, r"no SingleTimeSeries") IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(1),
        Dates.Minute(30),
    )
end

@testset "Test transform_single_time_series! delete_existing removes old transforms" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    # Add two SingleTimeSeries with different resolutions.
    resolution1 = Dates.Minute(5)
    dates1 = create_dates("2020-01-01T00:00:00", resolution1, "2020-01-01T23:00:00")
    ta1 = TimeSeries.TimeArray(dates1, rand(length(dates1)), [IS.get_name(component)])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("val1", ta1))

    resolution2 = Dates.Minute(10)
    dates2 = create_dates("2020-01-01T00:00:00", resolution2, "2020-01-01T23:00:00")
    ta2 = TimeSeries.TimeArray(dates2, rand(length(dates2)), [IS.get_name(component)])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("val2", ta2))

    horizon = Dates.Hour(1)
    interval = Dates.Minute(30)

    # Transform both resolutions without deleting.
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval;
        delete_existing = false,
    )

    all_metadata = collect(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.DeterministicSingleTimeSeries,
        ),
    )
    @test length(all_metadata) == 2

    # Call with delete_existing=true (the default) should remove old transforms and recreate.
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval;
        delete_existing = true,
    )

    all_metadata = collect(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.DeterministicSingleTimeSeries,
        ),
    )
    @test length(all_metadata) == 2
end

@testset "Test check_transform_single_time_series" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Minute(5)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:00:00")
    data = rand(length(dates))
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    ts = IS.SingleTimeSeries("val1", ta)
    IS.add_time_series!(sys, component, ts)

    # Valid parameters should return true.
    @test IS.check_transform_single_time_series(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(1),
        Dates.Minute(30),
    )

    # Horizon too large should return false.
    @test !IS.check_transform_single_time_series(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(100),
        Dates.Hour(1),
    )

    # Irregular period should return false.
    @test !IS.check_transform_single_time_series(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Month(1),
        Dates.Hour(1),
    )
end

@testset "Test check_transform_single_time_series after a transform" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-02T23:00:00")
    @test length(dates) == 48
    ta = TimeSeries.TimeArray(dates, rand(length(dates)), [IS.get_name(component)])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("val1", ta))

    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(24),
        Dates.Hour(1),
    )
    original = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, "val1")
    @test IS.get_horizon(original) == Dates.Hour(24)

    # The transform would delete the existing views first, so the check must too.
    @test IS.check_transform_single_time_series(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(12),
        Dates.Hour(1),
    )

    # The check rolled back: the original transform is untouched.
    after = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, "val1")
    @test IS.get_horizon(after) == Dates.Hour(24)
    @test IS.get_interval(after) == IS.get_interval(original)
    @test IS.get_count(after) == IS.get_count(original)

    # Asking about the *existing* views instead: incompatible parameters.
    @test !IS.check_transform_single_time_series(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(12),
        Dates.Hour(1);
        delete_existing = false,
    )
    @test IS.get_horizon(
        IS.get_time_series(IS.DeterministicSingleTimeSeries, component, "val1"),
    ) == Dates.Hour(24)

    # The check is a query: it answers on a read-only store, where the committing call
    # could not delete the existing views, so only compatible parameters pass.
    sys.time_series_manager.read_only = true
    @test !IS.check_transform_single_time_series(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(12),
        Dates.Hour(1),
    )
    @test IS.check_transform_single_time_series(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(24),
        Dates.Hour(1),
    )
    sys.time_series_manager.read_only = false

    # And the transform itself still succeeds with the parameters the check accepted.
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(12),
        Dates.Hour(1),
    )
    @test IS.get_horizon(
        IS.get_time_series(IS.DeterministicSingleTimeSeries, component, "val1"),
    ) == Dates.Hour(12)
end

@testset "Test Deterministic with a wrapped SingleTimeSeries different offsets" begin
    for in_memory in (true, false)
        sys = IS.SystemData(; time_series_in_memory = in_memory)
        component = IS.TestComponent("Component1", 5)
        IS.add_component!(sys, component)

        resolution = Dates.Hour(1)
        dates1 = create_dates("2020-01-01T00:00:00", resolution, "2020-01-02T00:00:00")
        dates2 = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:00:00")
        data1 = collect(1:length(dates1))
        data2 = collect(1:length(dates2))
        ta1 = TimeSeries.TimeArray(dates1, data1, [IS.get_name(component)])
        ta2 = TimeSeries.TimeArray(dates2, data2, [IS.get_name(component)])
        name1 = "val1"
        name2 = "val2"
        ts1 = IS.SingleTimeSeries(name1, ta1)
        ts2 = IS.SingleTimeSeries(name2, ta2)
        IS.add_time_series!(sys, component, ts1)
        IS.add_time_series!(sys, component, ts2)

        horizon_count = 1
        horizon = horizon_count * resolution
        interval = Dates.Hour(1)
        @test_throws IS.ConflictingInputsError IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            horizon,
            interval,
        )
    end
end

@testset "Test SingleTimeSeries transform with multiple forecasts per component" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Minute(5)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:05:00")
    data = collect(1:length(dates))
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    ts_names = []
    for i in 1:10
        name = string(UUIDs.uuid4())
        ts = IS.SingleTimeSeries(name, ta)
        IS.add_time_series!(sys, component, ts)
        push!(ts_names, name)
    end
    horizon_count = 6
    horizon = horizon_count * resolution

    interval = Dates.Minute(30)
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )

    for name in ts_names
        forecast = IS.get_time_series(IS.Deterministic, component, name)
        # Stored as a DeterministicSingleTimeSeries, but reads materialize it
        # into a regular Deterministic.
        @test _is_deterministic(forecast)
    end
end

@testset "Test SingleTimeSeries transform deletions" begin
    for in_memory in (true, false)
        sys = IS.SystemData(; time_series_in_memory = in_memory)
        component = IS.TestComponent("Component1", 5)
        IS.add_component!(sys, component)

        resolution = Dates.Minute(5)
        dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:05:00")
        data = collect(1:length(dates))
        ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
        name = "val"
        ts = IS.SingleTimeSeries(name, ta)
        IS.add_time_series!(sys, component, ts)
        horizon_count = 6
        horizon = horizon_count * resolution

        interval = Dates.Minute(30)
        IS.transform_single_time_series!(
            sys,
            IS.DeterministicSingleTimeSeries,
            horizon,
            interval,
        )

        # Ensure that deleting one doesn't delete the other.
        # Note: we block deletion of SingleTimeSeries when there is
        # a DeterministicSingleTimeSeries attached to it.
        if in_memory
            IS.remove_time_series!(sys, IS.Deterministic, component, name)
            @test IS.get_time_series(IS.SingleTimeSeries, component, name) isa
                  IS.SingleTimeSeries
        else
            IS.remove_time_series!(sys, IS.DeterministicSingleTimeSeries, component, name)
            @test IS.get_time_series(IS.SingleTimeSeries, component, name) isa
                  IS.SingleTimeSeries
        end
    end
end

@testset "Test DeterministicSingleTimeSeries with single window" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    horizon_count = 24
    horizon = horizon_count * resolution
    dates = collect(
        range(
            Dates.DateTime("2020-01-01T00:00:00");
            length = horizon_count,
            step = resolution,
        ),
    )
    data = collect(1:horizon_count)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)

    interval = Dates.Hour(horizon_count)
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )

    initial_times = collect(IS.get_forecast_initial_times(sys))
    @test initial_times == [Dates.DateTime("2020-01-01T00:00:00")]
    forecast = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, name)
    @test IS.get_interval(forecast) == Dates.Second(0)
    # The single window materializes to the full underlying series.
    @test IS.get_count(forecast) == 1
    @test TimeSeries.values(IS.get_window(forecast, dates[1])) == data
end

@testset "Test DeterministicSingleTimeSeries with interval = resolution" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    horizon_count = 24
    horizon = horizon_count * resolution
    dates = collect(
        range(
            Dates.DateTime("2020-01-01T00:00:00");
            length = horizon_count,
            step = resolution,
        ),
    )
    data = collect(1:horizon_count)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)

    interval = resolution
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )

    initial_times = collect(IS.get_forecast_initial_times(sys))
    @test initial_times == [Dates.DateTime("2020-01-01T00:00:00")]
    forecast = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, name)
    @test IS.get_interval(forecast) == interval
end

@testset "Test component removal with DeterministicSingleTimeSeries" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Minute(5)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:00:00")
    data = collect(1:length(dates))
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)
    horizon_count = 6
    horizon = horizon_count * resolution
    interval = Dates.Minute(10)
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )
    IS.remove_component!(sys, component)
    @test length(IS.get_components(IS.TestComponent, sys)) == 0
end

@testset "Test transform_single_time_series with irregular resolution" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 1)
    IS.add_component!(sys, component)

    resolution = Dates.Month(1)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2021-01-01T00:00:00")
    data = collect(1:length(dates))
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta; resolution = resolution)
    IS.add_time_series!(sys, component, ts)
    horizon_count = 12
    horizon = horizon_count * resolution
    interval = Dates.Month(1)
    @test_throws "transform_single_time_series! does not support irregular" IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )
end

@testset "Test transform_single_time_series with conflicting Deterministic" begin
    # Test 1: Transformation fails when Deterministic exists with same name, resolution, and features
    sys1 = IS.SystemData()
    component1 = IS.TestComponent("Component1", 1)
    IS.add_component!(sys1, component1)

    resolution = Dates.Hour(1)
    initial_time = Dates.DateTime("2020-01-01T00:00:00")

    # Add a Deterministic forecast with interval = 1 hour, horizon = 24 hours, 2 windows
    horizon_count = 24
    interval = Dates.Hour(1)
    other_time = initial_time + interval
    name = "power"
    forecast_data = SortedDict(
        initial_time => ones(horizon_count),
        other_time => ones(horizon_count) * 2,
    )
    forecast =
        IS.Deterministic(; data = forecast_data, name = name, resolution = resolution)
    IS.add_time_series!(sys1, component1, forecast)

    # Add a SingleTimeSeries with the same name, resolution, and no features
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-02T00:00:00")
    data = collect(1:length(dates))
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component1)])
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys1, component1, ts)

    # Attempt to transform - this should fail because there's already a Deterministic
    # with the same name, resolution, and features
    horizon = horizon_count * resolution
    @test_throws IS.ConflictingInputsError IS.transform_single_time_series!(
        sys1,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )

    # Test 2: Transformation succeeds when features are different
    sys2 = IS.SystemData()
    component2 = IS.TestComponent("Component2", 2)
    IS.add_component!(sys2, component2)

    forecast2 =
        IS.Deterministic(; data = forecast_data, name = name, resolution = resolution)
    IS.add_time_series!(sys2, component2, forecast2)

    ts_with_features = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(
        sys2,
        component2,
        ts_with_features;
        features = Dict("scenario" => "high"),
    )

    IS.transform_single_time_series!(
        sys2,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )
    @test IS.has_time_series(component2, IS.DeterministicSingleTimeSeries, name)
    @test IS.has_time_series(component2, IS.Deterministic, name)
    @test IS.has_time_series(
        component2,
        IS.SingleTimeSeries,
        name;
        features = Dict("scenario" => "high"),
    )

    # Test 3: Transformation succeeds when resolution is different
    sys3 = IS.SystemData()
    component3 = IS.TestComponent("Component3", 3)
    IS.add_component!(sys3, component3)

    forecast3 =
        IS.Deterministic(; data = forecast_data, name = name, resolution = resolution)
    IS.add_time_series!(sys3, component3, forecast3)

    # Add SingleTimeSeries with different resolution (30 minutes)
    resolution_30min = Dates.Minute(30)
    dates_30min =
        create_dates("2020-01-01T00:00:00", resolution_30min, "2020-01-02T00:00:00")
    data_30min = collect(1:length(dates_30min))
    ta_30min = TimeSeries.TimeArray(dates_30min, data_30min, [IS.get_name(component3)])
    ts_different_resolution =
        IS.SingleTimeSeries(name, ta_30min; resolution = resolution_30min)
    IS.add_time_series!(sys3, component3, ts_different_resolution)

    horizon_30min = 48 * resolution_30min  # 24 hours
    interval_30min = Dates.Minute(30)
    IS.transform_single_time_series!(
        sys3,
        IS.DeterministicSingleTimeSeries,
        horizon_30min,
        interval_30min,
    )
    @test IS.has_time_series(
        component3,
        IS.DeterministicSingleTimeSeries,
        name;
        resolution = resolution_30min,
    )
    @test IS.has_time_series(component3, IS.Deterministic, name; resolution = resolution)
end

function _test_add_single_time_series_type(test_value, type_name)
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    data_series =
        TimeSeries.TimeArray(
            range(initial_time; length = 365, step = resolution),
            test_value,
        )
    data = IS.SingleTimeSeries(; data = data_series, name = "test_c")
    IS.add_time_series!(sys, component, data)
    ts = IS.get_time_series(IS.SingleTimeSeries, component, "test_c";)
    @test split(IS.get_data_type(ts), '.')[end] == type_name
    @test reshape(TimeSeries.values(IS.get_data(ts)), 365) == TimeSeries.values(data_series)
    _test_add_single_time_series_helper(component, initial_time)
end

@testset "Test add SingleTimeSeries with LinearFunctionData Cost" begin
    _test_add_single_time_series_type(
        repeat([IS.LinearFunctionData(3.14, 1.23)], 365),
        "LinearFunctionData",
    )
end

@testset "Test add SingleTimeSeries with QuadraticFunctionData Cost" begin
    _test_add_single_time_series_type(
        repeat([IS.QuadraticFunctionData(999.0, 1.0, 0.5)], 365),
        "QuadraticFunctionData",
    )
end

@testset "Test add SingleTimeSeries with PiecewiseLinearData Cost" begin
    _test_add_single_time_series_type(
        repeat([IS.PiecewiseLinearData(repeat([(999.0, 1.0)], 5))], 365),
        "PiecewiseLinearData",
    )
end

@testset "Test add_time_series key carries owner and association_id" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    data = TimeSeries.TimeArray(
        range(initial_time; length = 24, step = resolution),
        ones(24),
    )
    ts = IS.SingleTimeSeries(; data = data, name = "val")
    key = IS.add_time_series!(sys, component, ts)

    # The owner is a column of the catalog row; the key is the id that finds it.
    row = only(IS.list_time_series_metadata(component))
    @test IS.get_owner_id(row) == IS.get_id(component)
    @test IS.get_owner_category(row) == IS.get_owner_category(component)
    @test IS.get_association_id(key) == IS.get_association_id(row)
    @test IS.get_time_series_key(row) == key
end

@testset "Test add_time_series (Deterministic) key carries owner and association_id" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    horizon_count = 24
    data = Dict(initial_time => rand(horizon_count), other_time => rand(horizon_count))
    forecast = IS.Deterministic("fx", data, resolution)

    # The add writes the row and hands back the key the store filed it under.
    key = IS.time_series_transaction(sys) do txn
        IS.add_time_series!(txn, component, forecast)
    end

    # The owner is a column of the catalog row; the key is the id that finds it.
    row = only(IS.list_time_series_metadata(component))
    @test IS.get_owner_id(row) == IS.get_id(component)
    @test IS.get_owner_category(row) == IS.get_owner_category(component)
    @test IS.get_association_id(key) == IS.get_association_id(row)
    @test IS.get_time_series_key(row) == key
end

@testset "Test add_time_series (NonSequentialTimeSeries) key carries owner and association_id" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    timestamps = [
        Dates.DateTime("2020-01-01T00:00:00"),
        Dates.DateTime("2020-01-01T04:00:00"),
        Dates.DateTime("2020-01-03T00:00:00"),
        Dates.DateTime("2020-01-10T00:00:00"),
    ]
    values = [10.0, 20.0, 30.0, 40.0]
    ts = IS.NonSequentialTimeSeries("events", timestamps, values)
    key = IS.add_time_series!(sys, component, ts)

    # The owner is a column of the catalog row; the key is the id that finds it.
    row = only(IS.list_time_series_metadata(component))
    @test IS.get_owner_id(row) == IS.get_id(component)
    @test IS.get_owner_category(row) == IS.get_owner_category(component)
    @test IS.get_association_id(key) == IS.get_association_id(row)
    @test IS.get_time_series_key(row) == key
end

@testset "Test get_time_series_key resolves by association_id" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    ts = IS.SingleTimeSeries(; name = "val", data = ta)
    key = IS.add_time_series!(sys, component, ts)

    store = IS.get_data_store(sys)
    resolved_key = IS.get_time_series_key(store, IS.get_association_id(key))
    @test resolved_key == key

    bogus_id = IS.get_association_id(key) + 1
    e = try
        IS.get_time_series_key(store, bogus_id)
        nothing
    catch err
        err
    end
    @test e isa ArgumentError
    @test occursin(string(bogus_id), e.msg)
end

# The key-addressed accessors look the association up by `association_id` and take every
# lookup attribute off the row it resolves to, so a key whose other fields have been
# doctored still reads the series the id names. These tests doctor them all to prove it:
# before, the name / resolution / features were the actual lookup and every one of these
# reads raised.
@testset "Test key accessors address a SingleTimeSeries by association_id" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), [IS.get_name(component)])
    key = IS.add_time_series!(
        sys, component, IS.SingleTimeSeries(; name = "val", data = ta);
        features = Dict("scenario" => "high"),
    )

    # There is nothing left to doctor: a key is its association id and the stored
    # type, and a read resolves everything else from the catalog. Rebuilding one
    # from the id alone is the strongest form of the property this used to check
    # by falsifying every other field.
    doctored = IS.TimeSeriesKey{IS.SingleTimeSeries{Float64}}(IS.get_association_id(key))

    @test IS.get_time_series_values(component, doctored) ==
          IS.get_time_series_values(component, key)
    @test IS.get_time_series_timestamps(component, doctored) ==
          IS.get_time_series_timestamps(component, key)
    @test IS.get_time_series_array(component, doctored) ==
          IS.get_time_series_array(component, key)
    @test IS.get_time_series_hash(component, doctored) ==
          IS.get_time_series_hash(component, key)

    # Slicing is computed from the resolved row's grid, not the doctored one.
    start_time = Dates.DateTime("2020-01-01T04:00:00")
    @test IS.get_time_series_values(
        component,
        doctored;
        start_time = start_time,
        len = 3,
    ) ==
          [5.0, 6.0, 7.0]

    IS.remove_time_series!(sys, component, doctored)
    @test isempty(IS.list_time_series_metadata(component))
end

@testset "Test key accessors address a Deterministic by association_id" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    data = Dict(initial_time => collect(1.0:24.0), other_time => collect(25.0:48.0))
    key = IS.time_series_transaction(sys) do txn
        IS.add_time_series!(txn, component, IS.Deterministic("fx", data, resolution))
    end

    # A key is its association id and the stored type; nothing else is carried,
    # so there is no descriptive field left to falsify.
    doctored = IS.TimeSeriesKey{IS.Deterministic{Float64}}(IS.get_association_id(key))

    @test IS.get_data(IS.get_time_series(component, doctored)) ==
          IS.get_data(IS.get_time_series(component, key))
    @test IS.get_time_series_hash(component, doctored) ==
          IS.get_time_series_hash(component, key)
    @test IS.get_time_series_values(component, doctored; start_time = other_time) ==
          collect(25.0:48.0)
end

@testset "Test key accessors address a NonSequentialTimeSeries by association_id" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    timestamps = [
        Dates.DateTime("2020-01-01T00:00:00"),
        Dates.DateTime("2020-01-01T04:00:00"),
        Dates.DateTime("2020-01-03T00:00:00"),
    ]
    values = [10.0, 20.0, 30.0]
    key = IS.add_time_series!(
        sys, component, IS.NonSequentialTimeSeries("events", timestamps, values),
    )

    # A key is its association id and the stored type; nothing else is carried,
    # so there is no descriptive field left to falsify.
    doctored =
        IS.TimeSeriesKey{IS.NonSequentialTimeSeries{Float64}}(IS.get_association_id(key))

    @test IS.get_time_series_values(component, doctored) == values
    @test IS.get_time_series_hash(component, doctored) ==
          IS.get_time_series_hash(component, key)
end

# The `owner` argument is not something the id can confirm, so it is enforced: a key read
# or removed against the wrong owner is a caller error, not a request to act on that
# owner's same-named series. Removal is the case that matters — without it the call would
# delete a series off a component the caller never named.
#
# The owner goes INTO the store call (`read_by_id` / `remove_by_ids!` take an `owner`),
# so the confirming and the acting are one operation. Checking here first would leave a
# window: an id survives a reassignment, so a row confirmed by one call can belong to
# someone else by the time the next one deletes it. That race is covered where it can be
# staged, in InfraStore's own suite.
@testset "Test key accessors reject a key belonging to another owner" begin
    sys = IS.SystemData()
    component1 = IS.TestComponent("Component1", 5)
    component2 = IS.TestComponent("Component2", 6)
    IS.add_component!(sys, component1)
    IS.add_component!(sys, component2)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    values1 = collect(1.0:24.0)
    values2 = collect(101.0:124.0)
    for (component, values) in ((component1, values1), (component2, values2))
        ta = TimeSeries.TimeArray(dates, values, [IS.get_name(component)])
        IS.add_time_series!(sys, component, IS.SingleTimeSeries(; name = "val", data = ta))
    end
    key1 = only(IS.list_time_series_metadata(component1))

    @test_throws ArgumentError IS.get_time_series(component2, key1)
    @test_throws ArgumentError IS.get_time_series_values(component2, key1)
    @test_throws ArgumentError IS.get_time_series_values(component2, key1; len = 3)
    @test_throws ArgumentError IS.get_time_series_array(component2, key1)
    @test_throws ArgumentError IS.get_time_series_hash(component2, key1)
    @test_throws ArgumentError IS.get_time_series_metadata(component2, key1)
    @test_throws ArgumentError IS.remove_time_series!(sys, component2, key1)

    # Both series survive the rejected calls, and each reads from its own owner.
    @test IS.get_time_series_values(component1, key1) == values1
    @test IS.get_time_series_values(
        component2, only(IS.list_time_series_metadata(component2)),
    ) == values2
end

# A key whose association is gone is not probed for first — the accessors are already
# committed to acting on it, so the miss surfaces as an error naming the id.
@testset "Test key accessors on a removed association" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), [IS.get_name(component)])
    key =
        IS.add_time_series!(sys, component, IS.SingleTimeSeries(; name = "val", data = ta))
    IS.remove_time_series!(sys, component, key)

    @test_throws ArgumentError IS.get_time_series(component, key)
    @test_throws ArgumentError IS.get_time_series_values(component, key; len = 3)
    @test_throws ArgumentError IS.get_time_series_hash(component, key)
    @test_throws ArgumentError IS.get_time_series_metadata(component, key)
    @test_throws ArgumentError IS.remove_time_series!(sys, component, key)
end

# The attributes a key deliberately does not carry are read back off the catalog row the
# id resolves to, so the row a caller holding only a key gets is the row
# `list_time_series_metadata` would have handed them — and it is current, not a snapshot
# taken when the key was made.
@testset "Test get_time_series_metadata by key" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), [IS.get_name(component)])
    features = Dict("scenario" => "high")
    key = IS.add_time_series!(
        sys, component, IS.SingleTimeSeries(; name = "val", data = ta);
        features = features,
    )

    md = IS.get_time_series_metadata(component, key)
    @test IS.get_time_series_key(md) == key
    @test IS.get_time_series_type(md) === IS.SingleTimeSeries{Float64}
    @test IS.get_name(md) == "val"
    @test IS.get_resolution(md) == resolution
    @test IS.get_initial_timestamp(md) == first(dates)
    @test IS.get_features(md) == features
    @test IS.get_owner_id(md) == IS.get_id(component)
    @test IS.get_data_hash(md) == IS.get_time_series_hash(component, key)

    # The same row `list_time_series_metadata` reports, reached by id instead of by filter.
    listed = only(IS.list_time_series_metadata(component))
    @test IS.get_name(md) == IS.get_name(listed)
    @test IS.get_association_id(md) == IS.get_association_id(listed)

    # A forecast row carries the window columns a static one leaves empty.
    initial_time = Dates.DateTime("2020-09-01")
    interval = Dates.Hour(1)
    fx_data = Dict(
        initial_time => collect(1.0:24.0),
        initial_time + interval => collect(25.0:48.0),
    )
    fx_key =
        IS.add_time_series!(sys, component, IS.Deterministic("fx", fx_data, resolution))
    fx_md = IS.get_time_series_metadata(component, fx_key)
    @test IS.get_time_series_type(fx_md) === IS.Deterministic{Float64}
    @test IS.get_horizon(fx_md) == resolution * 24
    @test IS.get_interval(fx_md) == interval
    @test IS.get_count(fx_md) == 2
end

# An id names exactly one catalog row. The attribute-addressed removal it replaced was
# blunter: a `nothing` interval matched *any* interval, so a SingleTimeSeries key could
# reach the DeterministicSingleTimeSeries derived from it, which shares its name,
# resolution and features and differs only by carrying one.
@testset "Test remove_time_series! by key removes exactly one association" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-02T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:length(dates)), ["val"])
    sts_key = IS.add_time_series!(sys, component, IS.SingleTimeSeries("val", ta))
    IS.transform_single_time_series!(
        sys, IS.DeterministicSingleTimeSeries, Dates.Hour(12), Dates.Hour(6),
    )
    @test length(IS.list_time_series_metadata(component)) == 2

    # The derived forecast holds the SingleTimeSeries down: removing its backing series
    # would orphan it, and the store refuses rather than removing either.
    e = try
        IS.remove_time_series!(sys, component, sts_key)
        nothing
    catch err
        err
    end
    @test e isa ArgumentError
    @test occursin("DeterministicSingleTimeSeries", e.msg)
    @test length(IS.list_time_series_metadata(component)) == 2

    # Removing the forecast by its own key leaves the SingleTimeSeries alone, even
    # though the two agree on name, resolution and features.
    dst_key = only(
        IS.list_time_series_metadata(
            component; time_series_type = IS.DeterministicSingleTimeSeries,
        ),
    )
    IS.remove_time_series!(sys, component, dst_key)
    @test IS.get_association_id(only(IS.list_time_series_metadata(component))) ==
          IS.get_association_id(sts_key)
    @test length(IS.get_time_series_values(component, sts_key)) == length(dates)
end

@testset "Test add_time_series" begin
    sys = IS.SystemData()
    name = "Component1"
    component_val = 5
    component = IS.TestComponent(name, component_val)
    IS.add_component!(sys, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(;
        name = name,
        data = ta,
    )
    IS.add_time_series!(sys, component, ts)
    ts = IS.get_time_series(IS.SingleTimeSeries, component, name; start_time = dates[1])
    @test ts isa IS.SingleTimeSeries

    name = "Component2"
    component2 = IS.TestComponent(name, component_val)
    @test_throws ArgumentError IS.add_time_series!(sys, component2, ts)

    # The component name will exist but not the component.
    component3 = IS.TestComponent(name, component_val)
    @test_throws ArgumentError IS.add_time_series!(sys, component3, ts)
end

# Yields `item` once; the first `iterate` call spends it, as a stream would.
mutable struct _SinglePass
    item::Any
    done::Bool
end
Base.IteratorSize(::Type{_SinglePass}) = Base.SizeUnknown()
Base.iterate(it::_SinglePass, _ = nothing) =
    it.done ? nothing : (it.done = true; (it.item, nothing))

@testset "Test add_time_series multiple components" begin
    sys = IS.SystemData()
    components = []
    len = 3
    for i in 1:len
        component = IS.TestComponent(string(i), i)
        IS.add_component!(sys, component)
        push!(components, component)
    end

    initial_time = Dates.DateTime("2020-01-01T00:00:00")
    end_time = Dates.DateTime("2020-01-01T23:00:00")
    dates = collect(initial_time:Dates.Hour(1):end_time)
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, ["1"])
    name = "val"
    ts = IS.SingleTimeSeries(;
        name = name,
        data = ta,
    )
    keys = IS.add_time_series!(sys, components, ts)
    @test keys isa Vector
    @test length(keys) == len
    @test length(unique(IS.get_association_id.(keys))) == len
    for (i, key) in enumerate(keys)
        # The owner is on the row the key resolves to, not on the key.
        row = only(IS.list_time_series_metadata(components[i]))
        @test IS.get_time_series_key(row) == key
        @test IS.get_owner_id(row) == IS.get_id(components[i])
    end

    # An iterator that advances on every `iterate` call loses no component, and an
    # empty collection is named.
    once = IS.TestComponent("once", 9)
    IS.add_component!(sys, once)
    @test length(IS.add_time_series!(sys, _SinglePass(once, false), ts)) == 1
    @test IS.has_time_series(once, IS.SingleTimeSeries, name)
    @test_throws ArgumentError IS.add_time_series!(sys, IS.TestComponent[], ts)

    hash_ta_main = nothing
    for i in 1:len
        component = IS.get_component(IS.TestComponent, sys, string(i))
        ts = IS.get_time_series(IS.SingleTimeSeries, component, name)
        hash_ta = hash(IS.get_data(ts))
        if i == 1
            hash_ta_main = hash_ta
        else
            @test hash_ta == hash_ta_main
        end
    end

    ts_storage = sys.time_series_manager.data_store
    @test typeof(ts_storage) === IS.Store
    @test IS.get_num_time_series(sys) == 1
end

@testset "Test get_time_series_multiple" begin
    sys = IS.SystemData()
    name = "Component1"
    component_val = 5
    component = IS.TestComponent(name, component_val)
    IS.add_component!(sys, component)
    initial_time1 = Dates.DateTime("2020-01-01T00:00:00")
    initial_time2 = Dates.DateTime("2020-01-02T00:00:00")

    dates1 = collect(initial_time1:Dates.Hour(1):Dates.DateTime("2020-01-01T23:00:00"))
    dates2 = collect(initial_time2:Dates.Hour(1):Dates.DateTime("2020-01-02T23:00:00"))
    data1 = collect(1:24)
    data2 = collect(25:48)
    ta1 = TimeSeries.TimeArray(dates1, data1, [IS.get_name(component)])
    ta2 = TimeSeries.TimeArray(dates2, data2, [IS.get_name(component)])
    time_series1 =
        IS.SingleTimeSeries(;
            name = "val",
            data = ta1,
        )
    time_series2 =
        IS.SingleTimeSeries(;
            name = "val2",
            data = ta2,
        )
    IS.add_time_series!(sys, component, time_series1)
    IS.add_time_series!(sys, component, time_series2)

    @test length(collect(IS.get_time_series_multiple(sys))) == 2
    @test length(collect(IS.get_time_series_multiple(component))) == 2
    @test length(collect(IS.get_time_series_multiple(sys))) == 2

    @test length(
        collect(IS.get_time_series_multiple(sys; type = IS.SingleTimeSeries)),
    ) == 2
    @test isempty(IS.get_time_series_multiple(sys; type = IS.Probabilistic))

    time_series = collect(IS.get_time_series_multiple(sys))
    @test length(time_series) == 2

    @test length(collect(IS.get_time_series_multiple(sys; name = "val"))) == 1
    @test isempty(IS.get_time_series_multiple(sys; name = "bad_name"))

    filter_func = x -> TimeSeries.values(IS.get_data(x))[12] == 12
    @test isempty(IS.get_time_series_multiple(sys, filter_func; name = "val2"))
end

@testset "Test add_time_series from TimeArray" begin
    sys = IS.SystemData()
    name = "Component1"
    component_val = 5
    component = IS.TestComponent(name, component_val)
    IS.add_component!(sys, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)
    time_series = IS.get_time_series(IS.SingleTimeSeries, component, name)
    @test time_series isa IS.SingleTimeSeries
end

@testset "Test remove_time_series" begin
    data = create_system_data(; with_time_series = true)
    components = collect(IS.iterate_components(data))
    @test length(components) == 1
    component = components[1]
    time_series = collect(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))
    @test length(time_series) == 1

    time_series = time_series[1]
    IS.remove_time_series!(
        data,
        typeof(time_series),
        component,
        IS.get_name(time_series),
    )

    @test isempty(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))
end

@testset "Test clear_time_series" begin
    data = create_system_data(; with_time_series = true)
    IS.clear_time_series!(data)
    @test isempty(IS.get_time_series_multiple(data))
end

@testset "Test compact_time_series! reclaims space after a removal" begin
    # On-disk, because reclaiming space is the whole point: an in-memory system
    # has no file to rewrite.
    data = create_system_data(; time_series_in_memory = false)
    component = first(IS.iterate_components(data))
    path = IS.get_file_path(data.time_series_manager.data_store)
    resolution = Dates.Hour(1)
    initial_time = Dates.DateTime("2020-01-01T00:00:00")

    IS.add_time_series!(
        data,
        component,
        IS.SingleTimeSeries(;
            name = "keep",
            data = TimeSeries.TimeArray(
                range(initial_time; length = 24, step = resolution),
                ones(24),
            ),
        ),
    )
    # A forecast large enough that dropping it clears HDF5's own size noise.
    horizon_count = 48
    IS.add_time_series!(
        data,
        component,
        IS.Deterministic(;
            name = "bulky",
            resolution = resolution,
            data = SortedDict(
                initial_time + (k - 1) * resolution =>
                    collect(Float64, 1:horizon_count) for k in 1:400
            ),
        ),
    )
    IS.remove_time_series!(data, IS.Deterministic, component, "bulky")

    before = filesize(path)
    report = IS.compact_time_series!(data)
    after = filesize(path)

    @test report.bytes_reclaimed == before - after > 0
    # The survivor still reads, and the system is usable across the file swap.
    @test IS.get_time_series_counts(data).static_time_series_count == 1
    kept = IS.get_time_series(IS.SingleTimeSeries, component, "keep")
    @test TimeSeries.values(IS.get_data(kept)) == ones(24)

    # An in-memory system compacts too; there is just no file to shrink.
    in_memory = create_system_data(; with_time_series = true, time_series_in_memory = true)
    @test IS.compact_time_series!(in_memory).bytes_reclaimed == 0

    # Read-only rejects it, like every other store mutation.
    data.time_series_manager.read_only = true
    @test_throws ArgumentError IS.compact_time_series!(data)
end

@testset "Test that remove_component removes time_series" begin
    data = create_system_data(; with_time_series = true)

    components = collect(IS.get_components(IS.InfrastructureSystemsComponent, data))
    @test length(components) == 1
    component = components[1]

    all_time_series = collect(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))
    @test length(all_time_series) == 1
    time_series = all_time_series[1]

    IS.remove_component!(data, component)
    @test isempty(IS.get_components(IS.InfrastructureSystemsComponent, data))
    @test isempty(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))
end

@testset "Test get_time_series_array" begin
    sys = IS.SystemData()
    name = "Component1"
    component_val = 5
    component = IS.TestComponent(name, component_val)
    IS.add_component!(sys, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(
        name,
        ta;
        normalization_factor = 1.0,
    )
    IS.add_time_series!(sys, component, ts)
    time_series = IS.get_time_series(IS.SingleTimeSeries, component, name)

    # Test both versions of the function.
    vals = IS.get_time_series_array(component, time_series)
    @test TimeSeries.timestamp(vals) == dates
    @test TimeSeries.values(vals) == data

    vals2 = IS.get_time_series_array(IS.SingleTimeSeries, component, name)
    @test TimeSeries.timestamp(vals2) == dates
    @test TimeSeries.values(vals2) == data
end

@testset "Test get subset of time_series" begin
    sys = create_system_data()
    components = collect(IS.get_components(IS.InfrastructureSystemsComponent, sys))
    @test length(components) == 1
    component = components[1]

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    data = collect(1:24)

    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)

    ts = IS.get_time_series(IS.SingleTimeSeries, component, name; start_time = dates[1])
    @test TimeSeries.timestamp(IS.get_data(ts))[1] == dates[1]
    @test length(ts) == 24

    ts = IS.get_time_series(IS.SingleTimeSeries, component, name; start_time = dates[3])
    @test TimeSeries.timestamp(IS.get_data(ts))[1] == dates[3]
    @test length(ts) == 22

    time_series = IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        name;
        start_time = dates[5],
        len = 10,
    )
    @test TimeSeries.timestamp(IS.get_data(time_series))[1] == dates[5]
    @test length(time_series) == 10
end

@testset "Test copy time_series no name mapping" begin
    sys = create_system_data()
    components = collect(IS.get_components(IS.InfrastructureSystemsComponent, sys))
    @test length(components) == 1
    component = components[1]

    initial_time = Dates.DateTime("2020-01-01T00:00:00")
    dates = collect(initial_time:Dates.Hour(1):Dates.DateTime("2020-01-01T23:00:00"))
    data = collect(1:24)

    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)

    component2 = IS.TestComponent("component2", 6)
    IS.add_component!(sys, component2)
    IS.copy_time_series!(component2, component)
    time_series = IS.get_time_series(IS.SingleTimeSeries, component2, name)
    @test time_series isa IS.SingleTimeSeries
    @test IS.get_initial_timestamp(time_series) == initial_time
    @test IS.get_name(time_series) == name
end

@testset "Test copy time_series name mapping" begin
    sys = create_system_data()
    components = collect(IS.get_components(IS.InfrastructureSystemsComponent, sys))
    @test length(components) == 1
    component = components[1]

    initial_time = Dates.DateTime("2020-01-01T00:00:00")
    dates = collect(initial_time:Dates.Hour(1):Dates.DateTime("2020-01-01T23:00:00"))
    data = collect(1:24)

    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name1 = "val1"
    ts = IS.SingleTimeSeries(name1, ta)
    IS.add_time_series!(sys, component, ts)

    component2 = IS.TestComponent("component2", 6)
    IS.add_component!(sys, component2)
    name2 = "val2"
    name_mapping = Dict((IS.get_name(component), name1) => name2)
    IS.copy_time_series!(component2, component; name_mapping = name_mapping)
    time_series = IS.get_time_series(IS.SingleTimeSeries, component2, name2)
    @test time_series isa IS.SingleTimeSeries
    @test IS.get_initial_timestamp(time_series) == initial_time
    @test IS.get_name(time_series) == name2
end

@testset "Test copy time_series name mapping, missing name" begin
    sys = create_system_data()
    components = collect(IS.get_components(IS.InfrastructureSystemsComponent, sys))
    @test length(components) == 1
    component = components[1]

    initial_time1 = Dates.DateTime("2020-01-01T00:00:00")
    end_time1 = Dates.DateTime("2020-01-01T23:00:00")
    dates1 = collect(initial_time1:Dates.Hour(1):end_time1)
    initial_time2 = Dates.DateTime("2020-01-02T00:00:00")
    end_time2 = Dates.DateTime("2020-01-02T23:00:00")
    dates2 = collect(initial_time2:Dates.Hour(1):end_time2)
    data = collect(1:24)

    ta1 = TimeSeries.TimeArray(dates1, data, [IS.get_name(component)])
    ta2 = TimeSeries.TimeArray(dates2, data, [IS.get_name(component)])
    name1 = "val1"
    name2a = "val2a"
    ts1 = IS.SingleTimeSeries(name1, ta1)
    ts2 = IS.SingleTimeSeries(name2a, ta2)
    IS.add_time_series!(sys, component, ts1)
    IS.add_time_series!(sys, component, ts2)

    component2 = IS.TestComponent("component2", 6)
    IS.add_component!(sys, component2)
    name2b = "val2b"
    name_mapping = Dict((IS.get_name(component), name2a) => name2b)
    IS.copy_time_series!(component2, component; name_mapping = name_mapping)
    time_series = IS.get_time_series(IS.SingleTimeSeries, component2, name2b)
    @test time_series isa IS.SingleTimeSeries
    @test IS.get_initial_timestamp(time_series) == initial_time2
    @test IS.get_name(time_series) == name2b
    @test_throws ArgumentError IS.get_time_series(
        IS.SingleTimeSeries,
        component2,
        name2a,
    )
end

@testset "Test copy time_series name mapping between supplemental attributes" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    attr1 = IS.TestSupplemental(; value = 1.0)
    attr2 = IS.TestSupplemental(; value = 2.0)
    IS.add_supplemental_attribute!(sys, component, attr1)
    IS.add_supplemental_attribute!(sys, component, attr2)

    initial_time = Dates.DateTime("2020-01-01T00:00:00")
    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), ["x"])
    IS.add_time_series!(sys, attr1, IS.SingleTimeSeries("x", ta))

    # An attribute has no name, so the mapping key is its integer id as a string.
    src_label = string(IS.get_id(attr1))
    IS.copy_time_series!(
        attr2,
        attr1;
        name_mapping = Dict((src_label, "x") => "y"),
    )
    copied = IS.get_time_series(IS.SingleTimeSeries, attr2, "y")
    @test copied isa IS.SingleTimeSeries
    @test IS.get_initial_timestamp(copied) == initial_time
    @test IS.get_name(copied) == "y"

    # A non-matching key copies nothing, and does not error.
    attr3 = IS.TestSupplemental(; value = 3.0)
    IS.add_supplemental_attribute!(sys, component, attr3)
    IS.copy_time_series!(
        attr3,
        attr1;
        name_mapping = Dict(("not-a-real-label", "x") => "y"),
    )
    @test isempty(IS.list_time_series_metadata(attr3))
end

@testset "Test copy time_series with transformed time series" begin
    sys = create_system_data(; time_series_in_memory = true)
    components = collect(IS.get_components(IS.InfrastructureSystemsComponent, sys))
    @test length(components) == 1
    component = components[1]

    resolution = Dates.Minute(5)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:00:00")
    data = collect(1:length(dates))
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)
    horizon_count = 6
    horizon = horizon_count * resolution
    interval = Dates.Minute(10)
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval,
    )

    component2 = IS.TestComponent("component2", 6)
    IS.add_component!(sys, component2)
    IS.copy_time_series!(component2, component)

    time_series = IS.get_time_series(IS.SingleTimeSeries, component2, name)
    @test time_series isa IS.SingleTimeSeries
    @test IS.get_initial_timestamp(time_series) == dates[1]
    @test IS.get_name(time_series) == name

    # The copy is performed inside the store against the same content-addressed array, so
    # the transformed forecast is still stored as a DeterministicSingleTimeSeries; reads
    # materialize it into a regular Deterministic like any other DST-backed read.
    time_series = IS.get_time_series(IS.DeterministicSingleTimeSeries, component2, name)
    @test _is_deterministic(time_series)
    @test IS.get_initial_timestamp(time_series) == dates[1]
    @test IS.get_name(time_series) == name
end

@testset "Test component-time_series being added to multiple systems" begin
    sys1 = IS.SystemData()
    sys2 = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys1, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys1, component, ts)

    @test_throws ArgumentError IS.add_component!(sys1, component)
end

@testset "Test time_series forwarding methods" begin
    data = create_system_data(; with_time_series = true)
    time_series = first(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))

    # Iteration
    size = 24
    @test length(time_series) == size
    i = 0
    for x in time_series
        i += 1
    end
    @test i == size

    # Indexing
    @test length(time_series[1:16]) == 16

    # when always returns a NonSequentialTimeSeries: the selected timestamps are a
    # calendar-predicate subset, not a regular grid.
    fcast = IS.when(time_series, TimeSeries.minute, 0)
    @test fcast isa IS.NonSequentialTimeSeries
    @test length(fcast) == 24
end

@testset "Test when returns the selected timestamps" begin
    initial_time = Dates.DateTime("2020-01-01T00:00:00")
    resolution = Dates.Hour(1)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-03T23:00:00")
    vals = collect(1.0:length(dates))
    ta = TimeSeries.TimeArray(dates, vals, ["val"])
    ts = IS.SingleTimeSeries("val", ta; units = "MW")

    selected = IS.when(ts, Dates.hour, 3)
    @test selected isa IS.NonSequentialTimeSeries
    @test length(selected) == 3
    @test IS.get_timestamps(selected) == [
        initial_time + Dates.Hour(3),
        initial_time + Dates.Day(1) + Dates.Hour(3),
        initial_time + Dates.Day(2) + Dates.Hour(3),
    ]
    @test IS.get_array(selected) == [4.0, 28.0, 52.0]
    @test IS.get_units(selected) == "MW"

    # An empty selection is an error, not a series with invented timestamps.
    @test_throws ArgumentError IS.when(ts, Dates.hour, 25)
    @test_throws ArgumentError IS.from(ts, last(dates) + resolution)
    @test_throws ArgumentError IS.to(ts, first(dates) - resolution)
end

@testset "Test time_series head" begin
    data = create_system_data(; with_time_series = true)
    time_series = first(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))
    fcast = IS.head(time_series)
    # head returns a length of 6 by default, but don't hard-code that.
    @test length(fcast) < length(time_series)

    fcast = IS.head(time_series, 10)
    @test length(fcast) == 10
end

@testset "Test time_series tail" begin
    data = create_system_data(; with_time_series = true)
    time_series = first(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))
    fcast = IS.tail(time_series)
    # tail returns a length of 6 by default, but don't hard-code that.
    @test length(fcast) < length(time_series)

    fcast = IS.head(time_series, 10)
    @test length(fcast) == 10
end

@testset "Test time_series from" begin
    data = create_system_data(; with_time_series = true)
    time_series = first(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))
    start_time = Dates.DateTime(Dates.today()) + Dates.Hour(3)
    fcast = IS.from(time_series, start_time)
    @test length(fcast) == 21
    @test TimeSeries.timestamp(IS.get_data(fcast))[1] == start_time
end

@testset "Test time_series to" begin
    data = create_system_data(; with_time_series = true)
    time_series = first(IS.get_time_series_multiple(data; type = IS.SingleTimeSeries))
    for end_time in (
        Dates.DateTime(Dates.today()) + Dates.Hour(15),
        Dates.DateTime(Dates.today()) + Dates.Hour(15) + Dates.Minute(5),
    )
        fcast = IS.to(time_series, end_time)
        @test length(fcast) == 16
        @test TimeSeries.timestamp(IS.get_data(fcast))[end] <= end_time
    end
end

@testset "Test Scenarios time_series" begin
    for in_memory in (true, false)
        sys = IS.SystemData(; time_series_in_memory = in_memory)
        sys = IS.SystemData()
        name = "Component1"
        name = "val"
        component = IS.TestComponent(name, 5)
        IS.add_component!(sys, component)

        initial_timestamp = Dates.DateTime("2020-01-01T00:00:00")
        resolution = Dates.Hour(1)
        other_timestamp = initial_timestamp + resolution
        horizon_count = 24
        horizon = horizon_count * resolution
        scenario_count = 2
        data_input = rand(horizon_count, scenario_count)
        data_input2 = rand(horizon_count, scenario_count)
        data = SortedDict(initial_timestamp => data_input, other_timestamp => data_input2)
        time_series = IS.Scenarios(;
            name = name,
            resolution = resolution,
            scenario_count = scenario_count,
            data = data,
        )
        fdata = IS.get_data(time_series)
        @test size(first(values(fdata)))[2] == 2
        @test initial_timestamp == first(keys((fdata)))
        @test data_input == first(values((fdata)))

        IS.add_time_series!(sys, component, time_series)
        time_series2 = IS.get_time_series(IS.Scenarios, component, name)
        @test time_series2 isa IS.Scenarios
        fdata2 = IS.get_data(time_series2)
        @test size(first(values(fdata2)))[2] == 2
        @test initial_timestamp == first(keys((fdata2)))
        @test data_input == first(values((fdata2)))
    end
end

@testset "Test Probabilistic time_series" begin
    for in_memory in (true, false)
        sys = IS.SystemData(; time_series_in_memory = in_memory)
        name = "Component1"
        name = "val"
        component = IS.TestComponent(name, 5)
        IS.add_component!(sys, component)

        initial_timestamp = Dates.DateTime("2020-01-01T00:00:00")
        resolution = Dates.Hour(1)
        other_timestamp = initial_timestamp + resolution
        horizon_count = 24
        horizon = horizon_count * resolution
        percentiles = 1:99
        data_input = rand(horizon_count, length(percentiles))
        data_input2 = rand(horizon_count, length(percentiles))
        data = SortedDict(initial_timestamp => data_input, other_timestamp => data_input2)
        time_series = IS.Probabilistic(;
            name = name,
            resolution = resolution,
            percentiles = percentiles,
            data = data,
        )
        fdata = IS.get_data(time_series)
        @test size(first(values(fdata)))[2] == length(percentiles)
        @test initial_timestamp == first(keys((fdata)))
        @test data_input == first(values((fdata)))

        IS.add_time_series!(sys, component, time_series)
        time_series2 = IS.get_time_series(IS.Probabilistic, component, name)
        @test time_series2 isa IS.Probabilistic
        fdata2 = IS.get_data(time_series2)
        @test size(first(values(fdata2)))[2] == length(percentiles)
        @test initial_timestamp == first(keys((fdata2)))
        @test data_input == first(values((fdata2)))
    end
end

@testset "Add time_series to unsupported struct" begin
    struct TestComponentNoTimeSeries <: IS.InfrastructureSystemsComponent
        name::AbstractString
        internal::IS.InfrastructureSystemsInternal
    end

    function TestComponentNoTimeSeries(name)
        return TestComponentNoTimeSeries(name, IS.InfrastructureSystemsInternal())
    end

    sys = IS.SystemData()
    name = "component"
    component = TestComponentNoTimeSeries(name)
    IS.add_component!(sys, component)
    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1:24), [IS.get_name(component)])
    time_series = IS.SingleTimeSeries(; name = "val", data = ta)
    @test_throws ArgumentError IS.add_time_series!(sys, component, time_series)
end

@testset "Test system time series parameters" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    @test isempty(IS.get_forecast_initial_times(sys))

    resolution = Dates.Hour(1)
    initial_time = Dates.DateTime("2020-09-01")
    second_time = initial_time + resolution
    name = "test_forecast"
    horizon_count = 24
    horizon = horizon_count * resolution
    data =
        SortedDict(initial_time => ones(horizon_count), second_time => ones(horizon_count))

    forecast = IS.Deterministic(; data = data, name = name, resolution = resolution)
    IS.add_time_series!(sys, component, forecast)

    sts_data =
        TimeSeries.TimeArray(
            range(initial_time; length = 365, step = resolution),
            ones(365),
        )
    sts = IS.SingleTimeSeries(; data = sts_data, name = "test_sts")
    IS.add_time_series!(sys, component, sts)

    @test IS.get_forecast_window_count(sys) == 2
    @test IS.get_forecast_horizon(sys) == horizon
    @test IS.get_forecast_initial_timestamp(sys) == initial_time
    @test IS.get_forecast_interval(sys) == second_time - initial_time
    @test IS.get_forecast_initial_times(sys) == [initial_time, second_time]
    @test collect(IS.get_initial_times(forecast)) ==
          collect(IS.get_forecast_initial_times(sys))
end

# TODO something like this could be much more widespread to reduce code duplication
default_time_params = (
    interval = Dates.Hour(1),
    initial_timestamp = Dates.DateTime("2020-09-01"),
    initial_times = collect(
        range(Dates.DateTime("2020-09-01"); length = 24, step = Dates.Hour(1)),
    ),
    horizon_count = 24,
)

function _test_get_time_series_option_type(test_data, in_memory, extended)
    sys = IS.SystemData(; time_series_in_memory = in_memory)
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    # Set baseline parameters for the rest of the tests.
    resolution = Dates.Minute(5)
    name = "test"

    forecast = if extended
        IS.Deterministic(; data = test_data, name = name, resolution = resolution)
    else
        IS.Deterministic(name, test_data, resolution)
    end
    IS.add_time_series!(sys, component, forecast)
    @test IS.get_forecast_window_count(sys) == length(test_data)

    f2 = IS.get_time_series(IS.Deterministic, component, name)
    @test IS.get_count(f2) == length(test_data)
    @test IS.get_initial_timestamp(f2) == default_time_params.initial_times[1]
    for (i, window) in enumerate(IS.iterate_windows(f2))
        @test TimeSeries.values(window) ==
              test_data[default_time_params.initial_times[i]]
    end

    if extended
        offset = 1
        count = 1
        it = default_time_params.initial_times[offset]
        f2 = IS.get_time_series(
            IS.Deterministic,
            component,
            name;
            start_time = it,
            count = count,
        )
        @test IS.get_initial_timestamp(f2) == it
        @test IS.get_count(f2) == count
        @test IS.get_horizon_count(f2) == default_time_params.horizon_count
        for (i, window) in enumerate(IS.iterate_windows(f2))
            @test TimeSeries.values(window) ==
                  test_data[default_time_params.initial_times[i + offset - 1]]
        end
    end

    offset = 12
    count = 5
    it = default_time_params.initial_times[offset]
    f2 = IS.get_time_series(
        IS.Deterministic,
        component,
        name;
        start_time = it,
        count = count,
    )
    @test IS.get_initial_timestamp(f2) == it
    @test IS.get_count(f2) == count
    @test IS.get_horizon_count(f2) == default_time_params.horizon_count
    for (i, window) in enumerate(IS.iterate_windows(f2))
        @test TimeSeries.values(window) ==
              test_data[default_time_params.initial_times[i + offset - 1]]
    end

    f2 = IS.get_time_series(
        IS.Deterministic,
        component,
        name;
        start_time = it,
        count = count,
        len = default_time_params.horizon_count - 1,
    )
    @test IS.get_initial_timestamp(f2) == it
    @test IS.get_count(f2) == count
    @test IS.get_horizon_count(f2) == default_time_params.horizon_count - 1
    for (i, window) in enumerate(IS.iterate_windows(f2))
        @test TimeSeries.values(window) ==
              test_data[default_time_params.initial_times[i + offset - 1]][1:(default_time_params.horizon_count - 1)]
    end

    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        name;
        start_time = it + Dates.Minute(1),
    )
end
@testset "Test get_time_series options" begin
    for in_memory in (true, false)
        _test_get_time_series_option_type(
            SortedDict{Dates.DateTime, Vector{Float64}}(
                it => ones(default_time_params.horizon_count) * i for
                (i, it) in enumerate(default_time_params.initial_times)
            ),
            in_memory,
            false,
        )
    end
end

@testset "Test get_time_series options for LinearFunctionData Cost" begin
    for in_memory in (true, false)
        _test_get_time_series_option_type(
            SortedDict{Dates.DateTime, Vector{IS.LinearFunctionData}}(
                it => repeat([IS.LinearFunctionData(3.14 * i, 1.23 * i)], 24) for
                (i, it) in enumerate(default_time_params.initial_times)
            ), in_memory, true)
    end
end

@testset "Test get_time_series options for QuadraticFunctionData Cost" begin
    for in_memory in (true, false)
        _test_get_time_series_option_type(
            SortedDict{Dates.DateTime, Vector{IS.QuadraticFunctionData}}(
                it => repeat([IS.QuadraticFunctionData(999.0, 1.0 * i, 1.23)], 24) for
                (i, it) in enumerate(default_time_params.initial_times)
            ), in_memory, true)
    end
end

@testset "Test get_time_series options for PiecewiseLinearData Cost" begin
    for in_memory in (true, false)
        _test_get_time_series_option_type(
            SortedDict{Dates.DateTime, Vector{IS.PiecewiseLinearData}}(
                it => repeat(
                    [IS.PiecewiseLinearData(repeat([(999.0, 1.0 * i)], 5))],
                    24,
                ) for
                (i, it) in enumerate(default_time_params.initial_times)
            ), in_memory, true)
    end
end

# DST analog of `_test_get_time_series_option_type`: build a long SingleTimeSeries,
# transform it into a DeterministicSingleTimeSeries (an internal storage type), and
# verify that sliced reads — which now materialize into a regular Deterministic —
# return the correct overlapping-window values for scalar and FunctionData data.
# `make_value(i)` returns the underlying value at 1-based index `i`; each forecast
# window is a contiguous `horizon_count`-length slice of those values.
function _test_dst_get_time_series_slices(in_memory, make_value)
    sys = IS.SystemData(; time_series_in_memory = in_memory)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    total = 24
    horizon_count = 6
    interval = resolution  # a window starts at every timestamp (interval_steps == 1)
    name = "val"
    dates =
        collect(range(Dates.DateTime("2020-01-01"); length = total, step = resolution))
    data = [make_value(i) for i in 1:total]
    sts = IS.SingleTimeSeries(; data = TimeSeries.TimeArray(dates, data), name = name)
    IS.add_time_series!(sys, component, sts)
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon_count * resolution,
        interval,
    )

    window_count = total - horizon_count + 1
    # Window `w` (1-based) starts at `dates[w]` and spans `horizon_count` values.
    expected(w) = data[w:(w + horizon_count - 1)]

    # A DST read returns a materialized Deterministic covering every window.
    full = IS.get_time_series(IS.Deterministic, component, name)
    @test _is_deterministic(full)
    @test IS.get_count(full) == window_count
    @test IS.get_initial_timestamp(full) == dates[1]
    @test IS.get_horizon_count(full) == horizon_count
    for (i, window) in enumerate(IS.iterate_windows(full))
        @test TimeSeries.values(window) == expected(i)
    end

    # start_time at a non-first window boundary + a strict count sub-range.
    offset = 5
    count = 4
    it = dates[offset]
    sub = IS.get_time_series(
        IS.Deterministic, component, name; start_time = it, count = count)
    @test IS.get_initial_timestamp(sub) == it
    @test IS.get_count(sub) == count
    @test IS.get_horizon_count(sub) == horizon_count
    for (i, window) in enumerate(IS.iterate_windows(sub))
        @test TimeSeries.values(window) == expected(offset + i - 1)
    end

    # Same sub-range, truncated to the first `len` horizon steps per window.
    len = horizon_count - 1
    trunc = IS.get_time_series(
        IS.Deterministic, component, name; start_time = it, count = count, len = len)
    @test IS.get_count(trunc) == count
    @test IS.get_horizon_count(trunc) == len
    for (i, window) in enumerate(IS.iterate_windows(trunc))
        @test TimeSeries.values(window) == expected(offset + i - 1)[1:len]
    end

    # A single-window slice (count == 1).
    one = IS.get_time_series(
        IS.Deterministic, component, name; start_time = it, count = 1)
    @test IS.get_count(one) == 1
    @test TimeSeries.values(IS.get_window(one, it)) == expected(offset)

    # A non-boundary start_time and an over-range count both error.
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic, component, name; start_time = it + Dates.Minute(1))
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic, component, name; start_time = it, count = window_count)
end

@testset "Test DeterministicSingleTimeSeries sliced reads" begin
    for in_memory in (true, false)
        _test_dst_get_time_series_slices(in_memory, i -> 1.0 * i)
    end
end

@testset "Test DeterministicSingleTimeSeries sliced reads LinearFunctionData" begin
    for in_memory in (true, false)
        _test_dst_get_time_series_slices(
            in_memory, i -> IS.LinearFunctionData(3.14 * i, 1.23 * i))
    end
end

@testset "Test DeterministicSingleTimeSeries sliced reads QuadraticFunctionData" begin
    for in_memory in (true, false)
        _test_dst_get_time_series_slices(
            in_memory, i -> IS.QuadraticFunctionData(999.0, 1.0 * i, 1.23))
    end
end

@testset "Test DeterministicSingleTimeSeries sliced reads PiecewiseLinearData" begin
    for in_memory in (true, false)
        _test_dst_get_time_series_slices(
            in_memory, i -> IS.PiecewiseLinearData(repeat([(999.0, 1.0 * i)], 5)))
    end
end

@testset "Test get_time_series_array SingleTimeSeries" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    name = "val"
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)

    # Get data from storage, defaults.
    ta2 = IS.get_time_series_array(IS.SingleTimeSeries, component, name)
    @test ta2 isa TimeSeries.TimeArray
    @test TimeSeries.timestamp(ta2) == dates
    @test TimeSeries.timestamp(ta2) ==
          IS.get_time_series_timestamps(IS.SingleTimeSeries, component, name)
    @test TimeSeries.values(ta2) == data
    @test TimeSeries.values(ta2) ==
          IS.get_time_series_values(IS.SingleTimeSeries, component, name)

    # Get data from storage, custom offsets
    ta2 = IS.get_time_series_array(
        IS.SingleTimeSeries,
        component,
        name;
        start_time = dates[5],
        len = 5,
    )
    @test TimeSeries.timestamp(ta2) == dates[5:9]
    @test TimeSeries.timestamp(ta2) == IS.get_time_series_timestamps(
        IS.SingleTimeSeries,
        component,
        name;
        start_time = dates[5],
        len = 5,
    )
    @test TimeSeries.values(ta2) == data[5:9]
    @test TimeSeries.values(ta2) == IS.get_time_series_values(
        IS.SingleTimeSeries,
        component,
        name;
        start_time = dates[5],
        len = 5,
    )

    # Get data from cached instance, defaults
    ta2 = IS.get_time_series_array(component, ts)
    @test TimeSeries.timestamp(ta2) == dates
    @test TimeSeries.timestamp(ta2) == IS.get_time_series_timestamps(component, ts)
    @test TimeSeries.values(ta2) == data
    @test TimeSeries.values(ta2) == IS.get_time_series_values(component, ts)

    # Get data from cached instance, custom offsets
    ta2 = IS.get_time_series_array(component, ts; start_time = dates[5], len = 5)
    @test TimeSeries.timestamp(ta2) == dates[5:9]
    @test TimeSeries.timestamp(ta2) ==
          IS.get_time_series_timestamps(component, ts; start_time = dates[5], len = 5)
    @test TimeSeries.values(ta2) == data[5:9]
    @test TimeSeries.values(ta2) ==
          IS.get_time_series_values(component, ts; start_time = dates[5], len = 5)

    IS.clear_time_series!(sys)

    # Series re-added after clear.
    ts = IS.SingleTimeSeries(name, ta)
    IS.add_time_series!(sys, component, ts)
    ta2 = IS.get_time_series_array(IS.SingleTimeSeries, component, name)
    @test ta2 isa TimeSeries.TimeArray
    @test TimeSeries.timestamp(ta2) == dates
    @test TimeSeries.values(ta2) == data
    @test IS.get_time_series_timestamps(IS.SingleTimeSeries, component, name) == dates
    @test IS.get_time_series_values(IS.SingleTimeSeries, component, name) == data
end

# Irregular timestamps: no constant resolution.
const IRREGULAR_TIMESTAMPS = [
    Dates.DateTime("2020-01-01T00:00:00"),
    Dates.DateTime("2020-01-01T04:00:00"),
    Dates.DateTime("2020-01-03T00:00:00"),
    Dates.DateTime("2020-01-10T00:00:00"),
]

@testset "Test add NonSequentialTimeSeries" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    timestamps = IRREGULAR_TIMESTAMPS
    values = [10.0, 20.0, 30.0, 40.0]
    name = "events"
    ts = IS.NonSequentialTimeSeries(name, timestamps, values)
    @test typeof(ts) === IS.NonSequentialTimeSeries{Float64, 1}
    @test IS.get_resolution(ts) === nothing
    @test IS.get_initial_timestamp(ts) == timestamps[1]
    @test IS.length(ts) == 4
    @test IS.get_timestamps(ts) == timestamps
    @test IS.get_array(ts) == values
    @test eltype(ts) === Float64
    IS.add_time_series!(sys, component, ts)

    got = IS.get_time_series(IS.NonSequentialTimeSeries, component, name)
    @test IS.get_timestamps(got) == timestamps
    @test IS.get_array(got) == values
    @test IS.get_resolution(got) === nothing

    # Slice on the irregular time axis.
    sl = IS.get_time_series(
        IS.NonSequentialTimeSeries,
        component,
        name;
        start_time = timestamps[3],
        len = 2,
    )
    @test IS.get_timestamps(sl) == timestamps[3:4]
    @test IS.get_array(sl) == values[3:4]

    # A start_time that is not a stored timestamp is rejected.
    @test_throws ArgumentError IS.get_time_series(
        IS.NonSequentialTimeSeries,
        component,
        name;
        start_time = Dates.DateTime("2020-01-02T00:00:00"),
    )
    # An over-long request is rejected.
    @test_throws ArgumentError IS.get_time_series(
        IS.NonSequentialTimeSeries,
        component,
        name;
        start_time = timestamps[3],
        len = 5,
    )

    # Duplicate add (same name + features) is rejected.
    @test_throws ArgumentError IS.add_time_series!(
        sys,
        component,
        IS.NonSequentialTimeSeries(name, timestamps, values),
    )

    # A non-sequential series is irregular, so its row carries no resolution.
    keys = collect(IS.list_time_series_metadata(component))
    @test length(keys) == 1
    key = keys[1]
    @test IS.get_time_series_type(key) <: IS.NonSequentialTimeSeries
    @test IS.get_resolution(key) === nothing
    @test IS.get_name(key) == name
    @test IS.length(key) == 4
    interval = Dates.Hour(1)
    for operation in (
        () -> IS.get_time_series(
            IS.NonSequentialTimeSeries, component, name; interval = interval),
        () -> IS.get_time_series_key(
            IS.NonSequentialTimeSeries, component, name; interval = interval),
        () -> IS.list_time_series_metadata(
            component;
            time_series_type = IS.NonSequentialTimeSeries,
            interval = interval,
        ),
        () -> IS.has_time_series(
            component, IS.NonSequentialTimeSeries, name; interval = interval),
        () -> IS.get_time_series_hashes(
            (component,), IS.NonSequentialTimeSeries, name; interval = interval),
        () -> IS.remove_time_series!(
            sys, IS.NonSequentialTimeSeries, component, name; interval = interval),
        () -> IS.remove_time_series!(
            sys, IS.NonSequentialTimeSeries; interval = interval),
    )
        @test_throws ArgumentError operation()
    end
    # Retrieval through the key round-trips.
    got_by_key = IS.get_time_series(component, key)
    @test IS.get_timestamps(got_by_key) == timestamps
    @test IS.get_array(got_by_key) == values
end

@testset "Test NonSequentialTimeSeries validation" begin
    timestamps = [
        Dates.DateTime("2020-01-01T00:00:00"),
        Dates.DateTime("2020-01-01T04:00:00"),
    ]
    # Mismatched timestamp/value counts are rejected at construction.
    @test_throws IS.ConflictingInputsError IS.NonSequentialTimeSeries(
        "bad",
        timestamps,
        [1.0, 2.0, 3.0],
    )

    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    # Non-increasing timestamps are rejected on add (check_time_series_data).
    nonincreasing = [
        Dates.DateTime("2020-01-01T00:00:00"),
        Dates.DateTime("2020-01-01T04:00:00"),
        Dates.DateTime("2020-01-01T04:00:00"),
    ]
    bad = IS.NonSequentialTimeSeries("bad", nonincreasing, [1.0, 2.0, 3.0])
    @test_throws IS.ConflictingInputsError IS.add_time_series!(sys, component, bad)
end

@testset "Test NonSequentialTimeSeries slicing helpers" begin
    timestamps = IRREGULAR_TIMESTAMPS
    values = [10.0, 20.0, 30.0, 40.0]
    ts = IS.NonSequentialTimeSeries("events", timestamps, values)

    h = IS.head(ts, 2)
    @test typeof(h) === typeof(ts)
    @test IS.get_timestamps(h) == timestamps[1:2]
    @test IS.get_array(h) == values[1:2]

    t = IS.tail(ts, 2)
    @test IS.get_timestamps(t) == timestamps[3:4]
    @test IS.get_array(t) == values[3:4]

    f = IS.from(ts, timestamps[3])
    @test IS.get_timestamps(f) == timestamps[3:4]

    to = IS.to(ts, timestamps[2])
    @test IS.get_timestamps(to) == timestamps[1:2]

    ta = IS.get_time_array(ts)
    @test eltype(ta) === Tuple{Dates.DateTime, Float64}
    @test TimeSeries.timestamp(ta) == timestamps
    @test TimeSeries.values(ta) == values
end

@testset "Test get_time_series_array NonSequentialTimeSeries" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    timestamps = IRREGULAR_TIMESTAMPS
    values = collect(1.0:4.0)
    name = "events"
    ts = IS.NonSequentialTimeSeries(name, timestamps, values)
    IS.add_time_series!(sys, component, ts)

    ta = IS.get_time_series_array(IS.NonSequentialTimeSeries, component, name)
    @test eltype(ta) === Tuple{Dates.DateTime, Float64}
    @test TimeSeries.timestamp(ta) == timestamps
    @test TimeSeries.values(ta) == values
    @test IS.get_time_series_timestamps(IS.NonSequentialTimeSeries, component, name) ==
          timestamps
    @test IS.get_time_series_values(IS.NonSequentialTimeSeries, component, name) == values

    # Custom offsets.
    ta2 = IS.get_time_series_array(
        IS.NonSequentialTimeSeries,
        component,
        name;
        start_time = timestamps[2],
        len = 2,
    )
    @test TimeSeries.timestamp(ta2) == timestamps[2:3]
    @test TimeSeries.values(ta2) == values[2:3]
end

@testset "Test NonSequentialTimeSeries with FunctionData" begin
    timestamps = [
        Dates.DateTime("2020-01-01T00:00:00"),
        Dates.DateTime("2020-01-01T04:00:00"),
        Dates.DateTime("2020-01-03T00:00:00"),
    ]
    cases = (
        [IS.LinearFunctionData(Float64(i), Float64(2i)) for i in 1:3],
        [IS.QuadraticFunctionData(Float64(i), Float64(2i), Float64(3i)) for i in 1:3],
        [
            IS.PiecewiseLinearData([(0.0, 0.0), (Float64(i), Float64(2i))]) for
            i in 1:3
        ],
    )
    for (idx, values) in enumerate(cases)
        sys = IS.SystemData()
        component = IS.TestComponent("Component1", 5)
        IS.add_component!(sys, component)
        name = "curves_$idx"
        ts = IS.NonSequentialTimeSeries(name, timestamps, values)
        IS.add_time_series!(sys, component, ts)

        got = IS.get_time_series(IS.NonSequentialTimeSeries, component, name)
        @test IS.get_timestamps(got) == timestamps
        @test IS.get_array(got) == values
    end
end

@testset "Test get_time_series_array Deterministic" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    resolution = Dates.Minute(5)
    interval = Dates.Hour(1)
    initial_timestamp = Dates.DateTime("2020-09-01")
    initial_times = collect(range(initial_timestamp; length = 2, step = interval))
    name = "test"
    horizon_count = 24
    data = SortedDict{Dates.DateTime, Vector{Float64}}(
        it => ones(horizon_count) * i for (i, it) in enumerate(initial_times)
    )

    forecast =
        IS.Deterministic(name, data, resolution)
    IS.add_time_series!(sys, component, forecast)
    start_time = initial_timestamp + interval
    # Verify all permutations with defaults.
    ta2 =
        IS.get_time_series_array(
            IS.Deterministic,
            component,
            name;
            start_time = start_time,
        )

    @test ta2 isa TimeSeries.TimeArray
    @test TimeSeries.timestamp(ta2) ==
          collect(range(start_time; length = horizon_count, step = resolution))
    @test TimeSeries.timestamp(ta2) == IS.get_time_series_timestamps(
        IS.Deterministic,
        component,
        name;
        start_time = start_time,
    )
    @test TimeSeries.timestamp(ta2) ==
          IS.get_time_series_timestamps(component, forecast; start_time = start_time)
    @test TimeSeries.values(ta2) == data[initial_times[2]]
    @test TimeSeries.values(ta2) == IS.get_time_series_values(
        IS.Deterministic,
        component,
        name;
        start_time = start_time,
    )
    @test TimeSeries.values(ta2) ==
          IS.get_time_series_values(component, forecast; start_time = start_time)
    @test TimeSeries.values(ta2) ==
          TimeSeries.values(
        IS.get_time_series_array(component, forecast; start_time = start_time),
    )

    # Custom length
    len = 10
    @test TimeSeries.timestamp(ta2)[1:10] == IS.get_time_series_timestamps(
        IS.Deterministic,
        component,
        name;
        start_time = start_time,
        len = 10,
    )
    @test TimeSeries.timestamp(ta2)[1:10] ==
          IS.get_time_series_timestamps(
        component,
        forecast;
        start_time = start_time,
        len = 10,
    )
    @test TimeSeries.values(ta2)[1:10] == IS.get_time_series_values(
        IS.Deterministic,
        component,
        name;
        start_time = start_time,
        len = len,
    )
    @test TimeSeries.values(ta2)[1:10] ==
          IS.get_time_series_values(component, forecast; start_time = start_time, len = 10)
    @test TimeSeries.values(ta2)[1:10] == TimeSeries.values(
        IS.get_time_series_array(component, forecast; start_time = start_time, len = 10),
    )
end

@testset "Test get_time_series_array Probabilistic" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    data1 = rand(horizon_count, 99)
    data2 = rand(horizon_count, 99)
    data_vec = Dict(initial_time => data1, other_time => data2)
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    forecast = IS.Probabilistic(
        name,
        data_vec,
        collect(range(0.01, 0.99; length = 99)),
        resolution,
    )
    IS.add_time_series!(sys, component, forecast)
    @test IS.has_time_series(component)
    @test IS.get_initial_timestamp(forecast) == initial_time
    forecast_retrieved =
        IS.get_time_series(
            IS.Probabilistic,
            component,
            "test";
            start_time = initial_time,
        )
    @test IS.get_initial_timestamp(forecast_retrieved) == initial_time
    t = IS.get_time_series_array(
        IS.Probabilistic,
        component,
        "test";
        start_time = initial_time,
    )
    @test size(t) == (24, 99)
    @test TimeSeries.values(t) == data1

    t = IS.get_time_series_array(
        IS.Probabilistic,
        component,
        "test";
        start_time = initial_time,
        len = 12,
    )
    @test size(t) == (12, 99)
    @test TimeSeries.values(t) == data1[1:12, :]
    t_other =
        IS.get_time_series(IS.Probabilistic, component, "test"; start_time = other_time)
    @test collect(keys(IS.get_data(t_other)))[1] == other_time
end

@testset "Test get_time_series_array Scenarios" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    data1 = rand(horizon_count, 99)
    data2 = rand(horizon_count, 99)
    data_vec = Dict(initial_time => data1, other_time => data2)
    sys = IS.SystemData()
    component_name = "Component1"
    component = IS.TestComponent(component_name, 5)
    IS.add_component!(sys, component)
    forecast = IS.Scenarios(name, data_vec, resolution)
    IS.add_time_series!(sys, component, forecast)
    @test IS.has_time_series(component)
    @test IS.get_initial_timestamp(forecast) == initial_time
    forecast_retrieved =
        IS.get_time_series(IS.Scenarios, component, "test"; start_time = initial_time)
    @test IS.get_initial_timestamp(forecast_retrieved) == initial_time
    t = IS.get_time_series_array(
        IS.Scenarios,
        component,
        "test";
        start_time = initial_time,
    )
    @test size(t) == (24, 99)
    @test TimeSeries.values(t) == data1

    t = IS.get_time_series_array(
        IS.Scenarios,
        component,
        "test";
        start_time = initial_time,
        len = 12,
    )
    @test size(t) == (12, 99)
    @test TimeSeries.values(t) == data1[1:12, :]
    t_other =
        IS.get_time_series(IS.Scenarios, component, "test"; start_time = other_time)
    @test collect(keys(IS.get_data(t_other)))[1] == other_time
end

@testset "Test forecasts with one-period windows" begin
    # A forecast declares its resolution, so a window of a single period is complete: a
    # one-hour horizon at hourly resolution, stepped every hour.
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    resolution = Dates.Hour(1)
    initial_times = [Dates.DateTime("2020-09-01") + Dates.Hour(h) for h in 0:2]

    one_dim = SortedDict(t => [Float64(i)] for (i, t) in enumerate(initial_times))
    two_dim = SortedDict(t => fill(Float64(i), 1, 3) for (i, t) in enumerate(initial_times))
    forecasts = (
        IS.Deterministic("deterministic", one_dim, resolution),
        IS.Probabilistic("probabilistic", two_dim, [0.1, 0.5, 0.9], resolution),
        IS.Scenarios("scenarios", two_dim, resolution),
    )
    for forecast in forecasts
        IS.add_time_series!(sys, component, forecast)
    end
    for forecast in forecasts
        T = typeof(forecast)
        name = IS.get_name(forecast)
        stored = IS.get_time_series(T, component, name)
        @test IS.get_horizon_count(stored) == 1
        @test IS.get_horizon(stored) == resolution
        @test IS.get_interval(stored) == resolution
        @test collect(IS.get_initial_times(stored)) == initial_times
        for (i, t) in enumerate(initial_times)
            values = IS.get_time_series_values(T, component, name; start_time = t)
            @test size(values, 1) == 1
            @test all(==(Float64(i)), values)
        end
    end
end

@testset "Test transform to one-period windows" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    resolution = Dates.Hour(1)
    dates = collect(
        range(Dates.DateTime("2020-09-01"); step = resolution, length = 24),
    )
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), [IS.get_name(component)])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("val", ta))
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        resolution,
        resolution,
    )
    forecast = IS.get_time_series(IS.DeterministicSingleTimeSeries, component, "val")
    @test IS.get_horizon_count(forecast) == 1
    @test length(collect(IS.get_initial_times(forecast))) == 24
    @test IS.get_time_series_values(
        IS.DeterministicSingleTimeSeries,
        component,
        "val";
        start_time = dates[20],
    ) == [20.0]
end

@testset "Test conflicting time series parameters" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    resolution = Dates.Hour(1)
    initial_time = Dates.DateTime("2020-09-01")
    second_time = initial_time + resolution
    name = "test"
    horizon_count = 24

    # A window must hold at least one period.
    bad_data = SortedDict{Dates.DateTime, Vector{Float64}}(
        initial_time => Float64[],
        second_time => Float64[],
    )
    forecast = IS.Deterministic(; data = bad_data, name = name, resolution = resolution)
    @test_throws ArgumentError IS.add_time_series!(sys, component, forecast)

    # Arrays must have the same length.
    bad_data = SortedDict{Dates.DateTime, Vector{Float64}}(
        initial_time => ones(2),
        second_time => ones(3),
    )
    forecast = IS.Deterministic(;
        data = bad_data,
        name = name,
        resolution = resolution,
    )
    @test_throws DimensionMismatch IS.add_time_series!(sys, component, forecast)

    # Set baseline parameters for the rest of the tests.
    data =
        SortedDict{Dates.DateTime, Vector{Float64}}(
            initial_time => ones(horizon_count),
            second_time => ones(horizon_count),
        )
    forecast = IS.Deterministic(; data = data, name = name, resolution = resolution)
    IS.add_time_series!(sys, component, forecast)

    # Different initial time implies different interval, which is a separate group.
    initial_time2 = Dates.DateTime("2020-09-02")
    name = "test2"
    data =
        SortedDict{Dates.DateTime, Vector{Float64}}(
            initial_time2 => ones(horizon_count),
            second_time => ones(horizon_count),
        )

    forecast = IS.Deterministic(; data = data, name = name, resolution = resolution)
    IS.add_time_series!(sys, component, forecast)

    # Different resolutions are allowed as separate (resolution, interval) groups.
    resolution2 = Dates.Minute(5)
    name = "test4"
    data =
        SortedDict{Dates.DateTime, Vector{Float64}}(
            initial_time => ones(horizon_count),
            second_time => ones(horizon_count),
        )

    forecast = IS.Deterministic(; data = data, name = name, resolution = resolution2)
    IS.add_time_series!(sys, component, forecast)

    # Conflicting count
    name = "test3"
    third_time = second_time + resolution
    data = SortedDict(
        initial_time => ones(horizon_count),
        second_time => ones(horizon_count),
        third_time => ones(horizon_count),
    )

    forecast = IS.Deterministic(; data = data, name = name, resolution = resolution)
    @test_throws IS.ConflictingInputsError IS.add_time_series!(sys, component, forecast)
end

@testset "Test assign_new_id! for component with time series" begin
    for in_memory in (true, false)
        sys = IS.SystemData(; time_series_in_memory = in_memory)
        name = "Component1"
        component = IS.TestComponent(name, 5)
        IS.add_component!(sys, component)

        initial_time = Dates.DateTime("2020-09-01")
        resolution = Dates.Hour(1)
        name = "test"

        data =
            TimeSeries.TimeArray(
                range(initial_time; length = 24, step = resolution),
                ones(24),
            )
        data = IS.SingleTimeSeries(; data = data, name = name)
        IS.add_time_series!(sys, component, data)
        @test IS.get_time_series(IS.SingleTimeSeries, component, name) isa
              IS.SingleTimeSeries

        old_id = IS.get_id(component)
        IS.assign_new_id!(sys, component)
        new_id = IS.get_id(component)
        @test old_id != new_id

        # The time series storage uses component ids, so they must get updated.
        @test IS.get_time_series(IS.SingleTimeSeries, component, name) isa
              IS.SingleTimeSeries
    end
end

@testset "Test SingleTimeSeries shared by two component fields" begin
    for in_memory in (true, false)
        sys = IS.SystemData(; time_series_in_memory = in_memory)
        component = IS.TestComponent("Component1", 2; val2 = 3)
        IS.add_component!(sys, component)

        initial_time = Dates.DateTime("2020-01-01T00:00:00")
        end_time = Dates.DateTime("2020-01-01T23:00:00")
        dates = collect(initial_time:Dates.Hour(1):end_time)
        len = length(dates)
        resolution = Dates.Hour(1)
        data = rand(24)
        ta = TimeSeries.TimeArray(dates, data, ["1"])
        name1 = "val"
        name2 = "val2"
        ts1a = IS.SingleTimeSeries(;
            name = name1,
            data = ta,
        )
        IS.add_time_series!(sys, component, ts1a)
        ts2a = IS.SingleTimeSeries(ts1a, name2)
        IS.add_time_series!(sys, component, ts2a)
        @test IS.get_num_time_series(sys) == 1
        ts1b = IS.get_time_series(IS.SingleTimeSeries, component, name1)
        ts2b = IS.get_time_series(IS.SingleTimeSeries, component, name2)
        @test ts1b.data == ts2b.data
        ta_vals = TimeSeries.values(ta)
        @test IS.get_time_series_values(
            component,
            ts1b;
            start_time = initial_time,
        ) == ta_vals
        @test IS.get_time_series_values(
            component,
            ts2b;
            start_time = initial_time,
        ) == ta_vals
    end
end

function test_forecasts_with_shared_component_fields(forecast_type)
    for in_memory in (true, false)
        sys = IS.SystemData(; time_series_in_memory = in_memory)
        component = IS.TestComponent("Component1", 2; val2 = 3)
        IS.add_component!(sys, component)

        initial_time = Dates.DateTime("2020-01-01T00:00:00")
        end_time = Dates.DateTime("2020-01-01T23:00:00")
        dates = collect(initial_time:Dates.Hour(1):end_time)
        len = length(dates)
        resolution = Dates.Hour(1)
        other_time = initial_time + resolution
        name1 = "val"
        name2 = "val2"
        horizon_count = 24
        if forecast_type <: IS.Deterministic
            data =
                SortedDict(
                    initial_time => rand(horizon_count),
                    other_time => rand(horizon_count),
                )
            forecast1a = IS.Deterministic(;
                data = data,
                name = name1,
                resolution = resolution,
            )
        elseif forecast_type <: IS.Probabilistic
            data =
                Dict(
                    initial_time => rand(horizon_count, 99),
                    other_time => ones(horizon_count, 99),
                )
            forecast1a = IS.Probabilistic(
                name1,
                data,
                collect(range(0.01, 0.99; length = 99)),
                resolution,
            )
        elseif forecast_type <: IS.Scenarios
            data =
                Dict(
                    initial_time => rand(horizon_count, 99),
                    other_time => ones(horizon_count, 99),
                )
            forecast1a =
                IS.Scenarios(
                    name1,
                    data,
                    resolution,
                )
        else
            error("Unsupported forecast type: $forecast_type")
        end
        IS.add_time_series!(sys, component, forecast1a)
        forecast2a =
            forecast_type(forecast1a, name2)
        IS.add_time_series!(sys, component, forecast2a)
        @test IS.get_num_time_series(sys) == 1
        forecast1b = IS.get_time_series(forecast_type, component, name1)
        forecast2b = IS.get_time_series(forecast_type, component, name2)
        @test forecast1b.data == forecast2b.data
        expected = data[initial_time]
        @test IS.get_time_series_values(
            component,
            forecast1b;
            start_time = initial_time,
        ) == expected
        @test IS.get_time_series_values(
            component,
            forecast2b;
            start_time = initial_time,
        ) == expected
        IS.remove_time_series!(sys, forecast_type, component, "val")
        @test IS.get_num_time_series(sys) == 1
        @test IS.get_time_series_values(
            component,
            forecast2b;
            start_time = initial_time,
        ) == expected
        IS.remove_time_series!(sys, forecast_type, component, "val2")
        @test IS.get_num_time_series(sys) == 0
    end
end

@testset "Test Deterministic shared by two component fields" begin
    test_forecasts_with_shared_component_fields(IS.Deterministic)
end

@testset "Test Probabilistic shared by two component fields" begin
    test_forecasts_with_shared_component_fields(IS.Probabilistic)
end

@testset "Test Scenarios shared by two component fields" begin
    test_forecasts_with_shared_component_fields(IS.Scenarios)
end

@testset "Test custom time series directory via env" begin
    # The directory env var places the InfraStore backend's `.h5` file; the in-memory
    # backend has no on-disk file.
    @assert !haskey(ENV, IS.TIME_SERIES_DIRECTORY_ENV_VAR)
    path = mkpath("tmp-ts-dir")
    ENV[IS.TIME_SERIES_DIRECTORY_ENV_VAR] = path
    try
        sys = IS.SystemData(; time_series_in_memory = false)
        @test dirname(IS.get_file_path(sys.time_series_manager.data_store)) == abspath(path)
    finally
        pop!(ENV, IS.TIME_SERIES_DIRECTORY_ENV_VAR)
    end
end

# Deep-copies `sys` and drops the copy, returning only its scratch path. A separate
# function so nothing in the caller's frame roots the copy when it calls `GC.gc`.
@noinline function _scratch_path_of_dropped_copy(sys)
    return deepcopy(sys).time_series_manager.data_store.scratch_path
end

@testset "Test scratch time series stores are deleted (#670)" begin
    store_of(sys) = sys.time_series_manager.data_store
    mktempdir() do parent
        sys = IS.SystemData(; time_series_in_memory = false, time_series_directory = parent)
        component = IS.TestComponent("a", 1)
        IS.add_component!(sys, component)
        data = TimeSeries.TimeArray(
            range(Dates.DateTime("2020-01-01"); length = 24, step = Dates.Hour(1)),
            rand(24),
        )
        IS.add_time_series!(sys, component, IS.SingleTimeSeries(; name = "ts", data = data))
        path = store_of(sys).scratch_path
        # The layout is unchanged: `<directory>/<uuid>_time_series.h5`.
        @test path == IS.get_file_path(store_of(sys))
        @test dirname(path) == parent
        @test endswith(path, "_time_series.h5")

        # A deepcopy is scratch too, beside the original. Garbage collection removes it.
        copy_path = _scratch_path_of_dropped_copy(sys)
        @test copy_path != path
        @test dirname(copy_path) == parent
        GC.gc(true)
        GC.gc(true)
        @test !any(startswith(basename(copy_path)), readdir(parent))

        # Closing removes the files, sidecars included, and nothing else.
        IS.close!(store_of(sys))
        @test isempty(readdir(parent))
    end

    # A deepcopy of a store opened in place from a caller's directory never writes there.
    mktempdir() do dir
        sys = IS.SystemData(; time_series_in_memory = false)
        src = joinpath(dir, "ts.h5")
        IS.serialize(store_of(sys), src)
        opened = IS.open_infrastore_store(src; read_only = true)
        before = readdir(dir)  # after the open, which adds SQLite's `-wal`/`-shm`
        @test isnothing(opened.scratch_path)
        copied = deepcopy(opened)
        @test IS.catalog_mode(copied) == :memory
        @test dirname(copied.scratch_path) == abspath(tempdir())
        @test readdir(dir) == before
        IS.close!(copied)
        IS.close!(opened)
        @test isfile(src)
    end
end

@testset "Test time series counts" begin
    sys = create_system_data_shared_time_series(; time_series_in_memory = true)
    counts = IS.get_time_series_counts(sys)
    @test counts.static_time_series_count == 1
    @test counts.components_with_time_series == 2
end

@testset "Test serialization of time series keys" begin
    sys = IS.SystemData(; time_series_in_memory = true)
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    ta = TimeSeries.TimeArray(
        range(Dates.DateTime("2020-09-01"); length = 12, step = Dates.Hour(1)),
        collect(1.0:12.0),
    )
    key = IS.add_time_series!(
        sys,
        component,
        IS.SingleTimeSeries("test", ta);
        features = Dict("scenario" => "high"),
    )

    # A key goes on the wire as its association id and its stored type — the two
    # facts the store never rewrites, and between them everything a key is.
    serialized = IS.serialize(key)
    @test serialized["association_id"] == IS.get_association_id(key)
    @test serialized["time_series_type"] == "SingleTimeSeries"

    # No store needed to rebuild it: nothing on the wire has to be resolved.
    key2 = IS.deserialize(IS.TimeSeriesKey, serialized)
    @test key2 == key
    @test IS.get_association_id(key2) == IS.get_association_id(key)
    @test IS.get_time_series_type(key2) <: IS.SingleTimeSeries

    # An element type this version cannot name fails here, where the name is in
    # hand, rather than as a bare key that fails the field it is assigned to.
    @test_throws ArgumentError IS.deserialize(
        IS.TimeSeriesKey, merge(serialized, Dict("element_type" => "no_such_type")))
    @test_throws ArgumentError IS.deserialize(
        IS.TimeSeriesKey, Dict(k => v for (k, v) in serialized if k != "element_type"))
end

@testset "Test time series key survives system serialization as its association id" begin
    sys = IS.SystemData()
    owner = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, owner)
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    ta = TimeSeries.TimeArray(
        range(initial_time; length = 24, step = resolution),
        collect(1.0:24.0),
    )
    key = IS.add_time_series!(
        sys,
        owner,
        IS.SingleTimeSeries("closing_the_circle", ta),
    )
    original_values = IS.get_time_series_values(owner, key)

    # The key only reaches the JSON because a component holds it.
    holder = IS.TimeSeriesKeyTestComponent("KeyHolder", key)
    IS.add_component!(sys, holder)

    directory = mktempdir()
    filename = joinpath(directory, "key_round_trip.json")
    IS.prepare_for_serialization_to_file!(sys, filename; force = true)
    raw = IS.serialize(sys)
    open(filename, "w") do io
        JSON.json(io, raw)
    end

    holder_json = only(filter(c -> c["name"] == "KeyHolder", raw["components"]))
    @test holder_json["time_series_key"] == IS.serialize(key)
    @test holder_json["time_series_key"]["association_id"] == IS.get_association_id(key)

    # The field-by-field spelling is gone: a key crosses the wire as its id and its
    # stored type, the two facts the store never rewrites. None of the descriptive
    # columns it used to carry appear anywhere in the document.
    json_text = read(filename, String)
    @test !occursin("owner_category", json_text)
    @test !occursin("closing_the_circle", json_text)

    # Move the JSON and both store halves to a fresh directory, the way a shipped
    # system travels.
    test_dir = mktempdir(directory)
    path = mv(filename, joinpath(test_dir, basename(filename)))
    ts_base = raw["time_series_storage_file"]
    for f in (ts_base, ts_base * ".sqlite")
        src = joinpath(directory, f)
        isfile(src) && mv(src, joinpath(test_dir, basename(f)))
    end
    parsed = open(path) do io
        return JSON.parse(io; dicttype = Dict{String, Any})
    end

    orig = pwd()
    sys2 = try
        cd(dirname(path))
        restored = IS.deserialize(IS.SystemData, parsed)
        # No store scoping: a key rebuilds itself from the wire.
        for component in parsed["components"]
            type = IS.get_type_from_serialization_data(component)
            comp = IS.deserialize(type, component)
            IS.add_component!(restored, comp; allow_existing_time_series = true)
        end
        restored
    finally
        cd(orig)
    end

    holder2 = IS.get_component(IS.TimeSeriesKeyTestComponent, sys2, "KeyHolder")
    restored_key = holder2.time_series_key
    @test restored_key == key
    @test typeof(restored_key) === typeof(key)
    @test IS.get_association_id(restored_key) == IS.get_association_id(key)

    owner2 = IS.get_component(IS.TestComponent, sys2, "Component1")
    @test IS.get_time_series_values(owner2, restored_key) == original_values
end

@testset "Test get_time_series_timestamps with TimeSeriesKey" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    dates = collect(range(initial_time; length = 24, step = resolution))
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    ts_name = "test_single"
    ts = IS.SingleTimeSeries(; data = ta, name = ts_name)
    key = IS.add_time_series!(sys, component, ts)
    timestamps = IS.get_time_series_timestamps(component, key)
    @test timestamps == dates
    @test timestamps ==
          IS.get_time_series_timestamps(IS.SingleTimeSeries, component, ts_name)

    timestamps_subset =
        IS.get_time_series_timestamps(component, key; start_time = dates[5], len = 5)
    @test timestamps_subset == dates[5:9]
    @test timestamps_subset == IS.get_time_series_timestamps(
        IS.SingleTimeSeries, component, ts_name; start_time = dates[5], len = 5,
    )

    other_time = initial_time + resolution
    horizon_count = 12
    forecast_data = SortedDict{DateTime, Vector{Float64}}(
        initial_time => collect(1:horizon_count),
        other_time => collect(1:horizon_count) .+ 100,
    )
    forecast_name = "test_forecast"
    forecast = IS.Deterministic(;
        data = forecast_data,
        name = forecast_name,
        resolution = resolution,
    )
    forecast_key = IS.add_time_series!(sys, component, forecast)
    forecast_timestamps =
        IS.get_time_series_timestamps(component, forecast_key; start_time = other_time)
    expected_timestamps =
        collect(range(other_time; length = horizon_count, step = resolution))
    @test forecast_timestamps == expected_timestamps
    @test forecast_timestamps == IS.get_time_series_timestamps(
        IS.Deterministic, component, forecast_name; start_time = other_time,
    )
end

@testset "Test get_time_series_array with TimeSeriesKey" begin
    sys = IS.SystemData()
    name = "Component1"
    component_val = 5
    component = IS.TestComponent(name, component_val)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    dates = collect(range(initial_time; length = 24, step = resolution))
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    ts_name = "test_array"
    ts = IS.SingleTimeSeries(;
        data = ta,
        name = ts_name,
    )
    key = IS.add_time_series!(sys, component, ts)

    ta_result = IS.get_time_series_array(component, key)
    @test ta_result isa TimeSeries.TimeArray
    @test TimeSeries.timestamp(ta_result) == dates
    @test TimeSeries.values(ta_result) == data

    ta_by_name = IS.get_time_series_array(IS.SingleTimeSeries, component, ts_name)
    @test TimeSeries.timestamp(ta_result) == TimeSeries.timestamp(ta_by_name)
    @test TimeSeries.values(ta_result) == TimeSeries.values(ta_by_name)

    ta_subset = IS.get_time_series_array(component, key; start_time = dates[5], len = 5)
    @test TimeSeries.timestamp(ta_subset) == dates[5:9]
    @test TimeSeries.values(ta_subset) == data[5:9]

    other_time = initial_time + resolution
    horizon_count = 12
    forecast_data = SortedDict{DateTime, Vector{Float64}}(
        initial_time => ones(horizon_count),
        other_time => ones(horizon_count) * 2,
    )
    forecast_name = "test_forecast_array"
    forecast = IS.Deterministic(;
        data = forecast_data,
        name = forecast_name,
        resolution = resolution,
    )
    forecast_key = IS.add_time_series!(sys, component, forecast)

    ta_forecast = IS.get_time_series_array(component, forecast_key; start_time = other_time)
    expected_timestamps =
        collect(range(other_time; length = horizon_count, step = resolution))
    @test TimeSeries.timestamp(ta_forecast) == expected_timestamps
    @test TimeSeries.values(ta_forecast) == ones(horizon_count) * 2

    ta_forecast_by_name = IS.get_time_series_array(
        IS.Deterministic, component, forecast_name; start_time = other_time,
    )
    @test TimeSeries.timestamp(ta_forecast) == TimeSeries.timestamp(ta_forecast_by_name)
    @test TimeSeries.values(ta_forecast) == TimeSeries.values(ta_forecast_by_name)
end

@testset "Test get_time_series_values with TimeSeriesKey" begin
    sys = IS.SystemData()
    name = "Component1"
    component_val = 5
    component = IS.TestComponent(name, component_val)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    dates = collect(range(initial_time; length = 24, step = resolution))
    data = collect(1:24)
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    ts_name = "test_values"
    ts = IS.SingleTimeSeries(;
        data = ta,
        name = ts_name,
    )
    key = IS.add_time_series!(sys, component, ts)
    values = IS.get_time_series_values(component, key)
    @test values == data
    @test values == IS.get_time_series_values(IS.SingleTimeSeries, component, ts_name)

    values_subset =
        IS.get_time_series_values(component, key; start_time = dates[5], len = 5)
    @test values_subset == data[5:9]
    @test values_subset == IS.get_time_series_values(
        IS.SingleTimeSeries, component, ts_name; start_time = dates[5], len = 5,
    )

    other_time = initial_time + resolution
    horizon_count = 12
    forecast_data = SortedDict{DateTime, Vector{Float64}}(
        initial_time => ones(horizon_count),
        other_time => ones(horizon_count) * 2,
    )
    forecast_name = "test_forecast_values"
    forecast = IS.Deterministic(;
        data = forecast_data,
        name = forecast_name,
        resolution = resolution,
    )
    forecast_key = IS.add_time_series!(sys, component, forecast)
    forecast_values =
        IS.get_time_series_values(component, forecast_key; start_time = other_time)
    @test forecast_values == ones(horizon_count) * 2
    @test forecast_values == IS.get_time_series_values(
        IS.Deterministic, component, forecast_name; start_time = other_time,
    )
end

@testset "Test get_time_series functions with TimeSeriesKey and features" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    for scenario in ["high", "low"]
        dates = collect(range(initial_time; length = 24, step = resolution))
        data = scenario == "high" ? collect(1:24) : collect(24:-1:1)
        ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
        ts_name = "power"
        ts = IS.SingleTimeSeries(; data = ta, name = ts_name)
        IS.add_time_series!(sys, component, ts; features = Dict("scenario" => scenario))
    end

    # Features are a column of the catalog row, so the rows are what carries them
    # here; each row hands back the key that reads it.
    ts_keys = IS.list_time_series_metadata(component)

    for key in ts_keys
        timestamps = IS.get_time_series_timestamps(component, key)
        values = IS.get_time_series_values(component, key)

        @test length(timestamps) == 24
        @test length(values) == 24

        # Verify the values match the expected pattern
        if haskey(key.features, "scenario") && key.features["scenario"] == "high"
            @test values == collect(1:24)
        elseif haskey(key.features, "scenario") && key.features["scenario"] == "low"
            @test values == collect(24:-1:1)
        end
    end

    # Test with subset parameters
    high_key = filter(
        k -> haskey(k.features, "scenario") && k.features["scenario"] == "high",
        ts_keys,
    )[1]
    timestamps_subset = IS.get_time_series_timestamps(
        component,
        high_key;
        start_time = initial_time + resolution * 5,
        len = 10,
    )
    values_subset = IS.get_time_series_values(
        component,
        high_key;
        start_time = initial_time + resolution * 5,
        len = 10,
    )

    @test length(timestamps_subset) == 10
    @test length(values_subset) == 10
    @test values_subset == collect(6:15)
end

@testset "Test get_total_period" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    data =
        SortedDict(initial_time => rand(horizon_count), other_time => rand(horizon_count))

    forecast = IS.Deterministic(; data = data, name = name, resolution = resolution)
    IS.add_time_series!(sys, component, forecast)
    # The period runs to the *last timestamp* of the last window, which starts at
    # other_time, not one resolution past it.
    @test IS.get_forecast_total_period(sys) ==
          other_time + (horizon_count - 1) * resolution - initial_time
end

@testset "Test forecast window validation uses horizon, not length" begin
    t1 = Dates.DateTime("2020-01-01T00:00:00")
    t2 = t1 + Dates.Hour(1)
    resolution = Dates.Hour(1)

    # (horizon, member) windows with different horizons but the same element count:
    # `length` sees 6 for both, only `size(x, 1)` sees the mismatch.
    mismatched = IS.Probabilistic(;
        name = "test",
        data = SortedDict(t1 => zeros(2, 3), t2 => zeros(3, 2)),
        percentiles = [0.1, 0.5, 0.9],
        resolution = resolution,
    )
    @test_throws DimensionMismatch IS.check_time_series_data(mismatched)

    # A single-step horizon of five members is valid; a zero-step horizon is not.
    single_step = IS.Probabilistic(;
        name = "test",
        data = SortedDict(t1 => zeros(1, 5), t2 => zeros(1, 5)),
        percentiles = [0.1, 0.2, 0.3, 0.4, 0.5],
        resolution = resolution,
    )
    IS.check_time_series_data(single_step)
    @test IS.get_horizon_count(single_step) == 1
    no_steps = IS.Probabilistic(;
        name = "test",
        data = SortedDict(t1 => zeros(0, 5), t2 => zeros(0, 5)),
        percentiles = [0.1, 0.2, 0.3, 0.4, 0.5],
        resolution = resolution,
    )
    @test_throws ArgumentError IS.check_time_series_data(no_steps)

    # 2.8: an empty forecast dict is an ArgumentError, not a destructuring MethodError.
    @test_throws ArgumentError IS.Deterministic(;
        name = "test",
        data = SortedDict{Dates.DateTime, Vector{Float64}}(),
        resolution = resolution,
    )
end

@testset "Test by-name remove_time_series! tolerates a miss" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), ["x"])
    IS.add_time_series!(
        sys,
        component,
        IS.SingleTimeSeries("x", ta);
        features = Dict("s" => "a"),
    )

    # A by-name removal that matches nothing is a tolerated no-op ("remove if present"
    # idioms downstream rely on it); only the by-key form is strict.
    @test isnothing(IS.remove_time_series!(sys, IS.SingleTimeSeries, component, "unknown"))
    @test isnothing(IS.remove_time_series!(sys, IS.Deterministic, component, "x"))
    @test isnothing(
        IS.remove_time_series!(
            sys,
            IS.SingleTimeSeries,
            component,
            "x";
            features = Dict("s" => "b"),
        ),
    )
    # Nothing was removed by any of those.
    @test IS.has_time_series(component, IS.SingleTimeSeries, "x")

    # The system-wide bulk form stays a no-op on zero matches.
    empty_sys = IS.SystemData()
    IS.remove_time_series!(empty_sys, IS.SingleTimeSeries)
    @test IS.get_num_time_series(IS.get_data_store(empty_sys)) == 0

    # A real match still removes.
    IS.remove_time_series!(sys, IS.SingleTimeSeries, component, "x")
    @test !IS.has_time_series(component, IS.SingleTimeSeries, "x")
end

@testset "Test scalar forecast windows keep their element type" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    resolution = Dates.Hour(1)
    t0 = Dates.DateTime("2020-01-01T00:00:00")

    for T in (Int64, Float32, Float64)
        data = SortedDict(
            t0 + (i - 1) * resolution => T[T(j + i) for j in 1:4] for i in 1:3
        )
        name = "d_$(T)"
        ts = IS.Deterministic(; name = name, data = data, resolution = resolution)
        @test eltype(ts) === T
        IS.add_time_series!(sys, component, ts)
        got = IS.get_time_series(IS.Deterministic, component, name)
        @test typeof(got) == typeof(ts)
        @test eltype(got) === T
        @test IS.get_data(got) == IS.get_data(ts)
    end
end

@testset "Test member forecast windows keep their element type" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    resolution = Dates.Hour(1)
    t0 = Dates.DateTime("2020-01-01T00:00:00")

    for T in (Int64, Float32, Float64)
        # (horizon, member) windows
        data = SortedDict(
            t0 + (i - 1) * resolution => T[T(h + m + i) for h in 1:4, m in 1:2] for
            i in 1:3
        )
        prob = IS.Probabilistic("p_$T", data, [0.25, 0.75], resolution, resolution)
        @test prob isa IS.Probabilistic{T, 2}
        IS.add_time_series!(sys, component, prob)
        got = IS.get_time_series(IS.Probabilistic, component, "p_$T")
        @test typeof(got) == typeof(prob)
        @test IS.get_data(got) == IS.get_data(prob)
        @test IS.get_percentiles(got) == [0.25, 0.75]

        scen = IS.Scenarios("s_$T", data, 2, resolution, resolution)
        @test scen isa IS.Scenarios{T, 2}
        IS.add_time_series!(sys, component, scen)
        got = IS.get_time_series(IS.Scenarios, component, "s_$T")
        @test typeof(got) == typeof(scen)
        @test IS.get_data(got) == IS.get_data(scen)
        @test IS.get_scenario_count(got) == 2
    end
end

@testset "Test N-D static series reject ambiguous iteration" begin
    t0 = Dates.DateTime("2020-01-01T00:00:00")
    resolution = Dates.Hour(1)
    nd = IS.SingleTimeSeries("x", t0, resolution, rand(3, 2))
    @test length(nd) == 3
    @test !isempty(nd)  # goes through `length`, not the ambiguous `iterate`
    @test_throws ArgumentError collect(nd)
    @test_throws ArgumentError iterate(nd)
    # eachslice over the raw array is the documented alternative.
    @test length(collect(eachslice(IS.get_array(nd); dims = 1))) == 3

    nd_ns = IS.NonSequentialTimeSeries(
        "x",
        [t0, t0 + resolution, t0 + Dates.Hour(5)],
        rand(3, 2),
    )
    @test length(nd_ns) == 3
    @test !isempty(nd_ns)
    @test_throws ArgumentError collect(nd_ns)

    # 1-D iteration is unchanged.
    one_d = IS.SingleTimeSeries("x", t0, resolution, [1.0, 2.0, 3.0])
    @test collect(one_d) == [1.0, 2.0, 3.0]
    one_d_ns = IS.NonSequentialTimeSeries(
        "x",
        [t0, t0 + resolution, t0 + Dates.Hour(5)],
        [1.0, 2.0, 3.0],
    )
    @test collect(one_d_ns) == [1.0, 2.0, 3.0]
end

@testset "Test stale TimeSeriesKey reads are rejected" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    resolution = Dates.Hour(1)
    dates = create_dates("2020-01-01T00:00:00", resolution, "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), ["x"])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("x", ta))
    key = IS.get_time_series_key(IS.SingleTimeSeries, component, "x")
    @test length(IS.get_time_series_values(component, key)) == 24

    # A bad window on a live key is the caller's error, not a stale key.
    e = try
        IS.get_time_series_values(component, key; start_time = dates[1], len = 25)
    catch e
        e
    end
    @test e isa ArgumentError
    @test !occursin("association_id", e.msg)

    # Replace the series with a shorter one under the same name.
    IS.remove_time_series!(sys, IS.SingleTimeSeries, component, "x")
    short_ta = TimeSeries.TimeArray(dates[1:10], collect(1.0:10.0), ["x"])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("x", short_ta))
    e = try
        IS.get_time_series_values(component, key)
    catch e
        e
    end
    @test e isa ArgumentError
    @test occursin("association_id", e.msg)
    # Even a window that fits the replacement is rejected by the id, not the shape.
    @test_throws ArgumentError IS.get_time_series_values(
        component, key; start_time = dates[1], len = 5,
    )

    # A fresh key reads fine.
    fresh = IS.get_time_series_key(IS.SingleTimeSeries, component, "x")
    @test length(IS.get_time_series_values(component, fresh)) == 10

    # The same for a NonSequentialTimeSeries, which has no shape to compare.
    ns = IS.NonSequentialTimeSeries("ns", collect(dates[1:5]), collect(1.0:5.0))
    IS.add_time_series!(sys, component, ns)
    ns_key = IS.get_time_series_key(IS.NonSequentialTimeSeries, component, "ns")
    IS.remove_time_series!(sys, IS.NonSequentialTimeSeries, component, "ns")
    IS.add_time_series!(
        sys, component,
        IS.NonSequentialTimeSeries("ns", collect(dates[6:10]), collect(6.0:10.0)),
    )
    @test_throws ArgumentError IS.get_time_series(component, ns_key)
end

@testset "Test stale forecast TimeSeriesKey reads are rejected" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    resolution = Dates.Hour(1)
    t0 = Dates.DateTime("2020-01-01T00:00:00")
    data = SortedDict(t0 + (i - 1) * resolution => collect(1.0:4.0) for i in 1:6)
    IS.add_time_series!(
        sys,
        component,
        IS.Deterministic(; name = "f", data = data, resolution = resolution),
    )
    key = IS.get_time_series_key(IS.Deterministic, component, "f")
    @test IS.get_count(IS.get_time_series(component, key)) == 6

    # A bad window on a live key is the caller's error, not a stale key.
    e = try
        IS.get_time_series(component, key; start_time = t0, count = 7)
    catch e
        e
    end
    @test e isa ArgumentError
    @test !occursin("association_id", e.msg)

    # Replace with the same count but a shorter horizon: the old shape heuristic
    # (start + count) would have passed this and then over-read the window.
    IS.remove_time_series!(sys, IS.Deterministic, component, "f")
    short = SortedDict(t0 + (i - 1) * resolution => collect(1.0:2.0) for i in 1:6)
    IS.add_time_series!(
        sys,
        component,
        IS.Deterministic(; name = "f", data = short, resolution = resolution),
    )
    e = try
        IS.get_time_series(component, key)
    catch e
        e
    end
    @test e isa ArgumentError
    @test occursin("association_id", e.msg)
    @test_throws ArgumentError IS.get_time_series(component, key; len = 3)

    IS.remove_time_series!(sys, IS.Deterministic, component, "f")
    short = SortedDict(t0 + (i - 1) * resolution => collect(1.0:4.0) for i in 1:3)
    IS.add_time_series!(
        sys,
        component,
        IS.Deterministic(; name = "f", data = short, resolution = resolution),
    )
    @test_throws ArgumentError IS.get_time_series(component, key)
    @test IS.get_count(
        IS.get_time_series(
            component,
            IS.get_time_series_key(IS.Deterministic, component, "f"),
        ),
    ) == 3
end

@testset "Test get_time_series_hashes rejects mixed owner kinds" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    attr = IS.TestSupplemental(; value = 1.0)
    IS.add_supplemental_attribute!(sys, component, attr)
    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), ["x"])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("x", ta))
    IS.add_time_series!(sys, attr, IS.SingleTimeSeries("x", ta))

    @test length(IS.get_time_series_hashes([component], IS.SingleTimeSeries, "x")) == 1
    @test length(IS.get_time_series_hashes([attr], IS.SingleTimeSeries, "x")) == 1
    @test_throws ArgumentError IS.get_time_series_hashes(
        [component, attr],
        IS.SingleTimeSeries,
        "x",
    )
end

@testset "Test orphaned time series owner ids are reported" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), ["x"])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("x", ta))

    # The only way to orphan an association: drop the component from the container while
    # keeping its time series rows, then clear the system's id index for it. (There is no
    # single public call that does this; `remove_component!(::SystemData, ...)` always
    # removes the series.)
    IS.remove_component!(sys.components, component; remove_time_series = false)
    IS._handle_component_removal!(sys, component)

    @test_throws ArgumentError collect(IS.get_time_series_multiple(sys))
    @test_throws ArgumentError collect(IS.iterate_components_with_time_series(sys))
    @test_throws ArgumentError IS.get_time_series_array_groups(sys; only_shared = false)
end

@testset "Test detached owner reads throw ArgumentError" begin
    c = IS.TestComponent("detached", 1)
    @test_throws ArgumentError IS.get_time_series(IS.SingleTimeSeries, c, "x")
    @test_throws ArgumentError IS.get_time_series_array(IS.SingleTimeSeries, c, "x")
    @test_throws ArgumentError IS.get_time_series_values(IS.SingleTimeSeries, c, "x")
    @test_throws ArgumentError IS.get_time_series_key(IS.SingleTimeSeries, c, "x")

    # A key from an attached component, used against a detached one.
    sys = IS.SystemData()
    attached = IS.TestComponent("attached", 1)
    IS.add_component!(sys, attached)
    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), ["x"])
    IS.add_time_series!(sys, attached, IS.SingleTimeSeries("x", ta))
    key = IS.get_time_series_key(IS.SingleTimeSeries, attached, "x")
    @test_throws ArgumentError IS.get_time_series_hash(c, key)

    # The nothing-tolerant accessors keep answering "empty".
    @test !IS.has_time_series(c)
    @test isempty(IS.list_time_series_metadata(c))
    @test isempty(collect(IS.get_time_series_multiple(c)))
end

@testset "Test get_time_series_hash on a removed series" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), ["x"])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("x", ta))
    key = IS.get_time_series_key(IS.SingleTimeSeries, component, "x")
    @test IS.get_time_series_hash(component, key) isa String

    IS.remove_time_series!(sys, IS.SingleTimeSeries, component, "x")
    @test_throws ArgumentError IS.get_time_series_hash(component, key)
end

@testset "Test abstract query types resolve through the key" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T23:00:00")
    ta = TimeSeries.TimeArray(dates, collect(1.0:24.0), ["x"])
    IS.add_time_series!(sys, component, IS.SingleTimeSeries("x", ta))

    resolved = IS.get_time_series(IS.StaticTimeSeries, component, "x")
    @test resolved isa IS.SingleTimeSeries
    @test IS.get_array(resolved) == collect(1.0:24.0)
    @test IS.get_time_series(IS.TimeSeriesData, component, "x") isa IS.SingleTimeSeries

    # A second static series of a different type under the same name is ambiguous.
    IS.add_time_series!(
        sys,
        component,
        IS.NonSequentialTimeSeries(
            "x",
            [dates[1], dates[2], dates[5]],
            [1.0, 2.0, 3.0],
        ),
    )
    @test_throws ArgumentError IS.get_time_series(IS.StaticTimeSeries, component, "x")
    # The concrete types still resolve unambiguously.
    @test IS.get_time_series(IS.SingleTimeSeries, component, "x") isa IS.SingleTimeSeries
    @test IS.get_time_series(IS.NonSequentialTimeSeries, component, "x") isa
          IS.NonSequentialTimeSeries
end

@testset "Test get_time_series_key on non-TS-backed curves" begin
    @test_throws ArgumentError IS.get_time_series_key(IS.LinearCurve(1.0, 2.0))
    @test_throws ArgumentError IS.get_time_series_key(IS.LinearFunctionData(1.0, 2.0))
end

@testset "Test get_length agrees with Base.length on a metadata row" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    resolution = Dates.Hour(1)
    initial_time = Dates.DateTime("2020-01-01T00:00:00")
    horizon_count = 24
    data = SortedDict(
        initial_time + (i - 1) * resolution => collect(1.0:horizon_count) for i in 1:3
    )
    IS.add_time_series!(
        sys,
        component,
        IS.Deterministic(; name = "f", data = data, resolution = resolution),
    )
    # These are row columns now: a key carries no length, count or horizon.
    md = only(IS.list_time_series_metadata(component; time_series_type = IS.Deterministic))
    @test IS.get_length(md) == horizon_count
    @test IS.get_length(md) == length(md)
    @test IS.get_count(md) == 3
    @test IS.get_horizon(md) == horizon_count * resolution
end

@testset "Test instance-form forecast accessors reject a non-window start_time" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    resolution = Dates.Hour(1)
    interval = Dates.Hour(6)
    t0 = Dates.DateTime("2020-01-01T00:00:00")
    data = SortedDict(t0 + (i - 1) * interval => collect(1.0:24.0) for i in 1:3)
    forecast = IS.Deterministic(;
        name = "f",
        data = data,
        resolution = resolution,
        interval = interval,
    )
    IS.add_time_series!(sys, component, forecast)

    @test_throws ArgumentError IS.get_time_series_values(
        component,
        forecast;
        start_time = t0 + Dates.Hour(9),
    )
    @test_throws ArgumentError IS.get_window(forecast, t0 + Dates.Hour(9))
end

@testset "Test NonSequentialTimeSeries accessors reject len <= 0" begin
    timestamps = [
        Dates.DateTime("2020-01-01T00:00:00"),
        Dates.DateTime("2020-01-01T01:00:00"),
        Dates.DateTime("2020-01-01T05:00:00"),
    ]
    ts = IS.NonSequentialTimeSeries("x", timestamps, [1.0, 2.0, 3.0])
    for bad_len in (0, -1)
        @test_throws ArgumentError IS.make_time_array(
            ts,
            timestamps[1];
            len = bad_len,
        )
    end
    @test length(IS.make_time_array(ts, timestamps[1]; len = 2)) == 2
end

@testset "Test store-backed accessors reject len/count < 1" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    ta = TimeSeries.TimeArray(
        range(initial_time; length = 12, step = resolution),
        collect(1.0:12.0),
    )
    static_key = IS.add_time_series!(sys, component, IS.SingleTimeSeries("static", ta))
    interval = Dates.Hour(6)
    data = SortedDict(
        initial_time + (i - 1) * interval => collect(1.0:24.0) for i in 1:3
    )
    forecast_key = IS.add_time_series!(
        sys,
        component,
        IS.Deterministic(;
            name = "forecast",
            data = data,
            resolution = resolution,
            interval = interval,
        ),
    )

    # `len` and `count` are counts, and the store takes them as unsigned: a
    # negative one has to raise the accessors' own ArgumentError here rather than
    # an InexactError out of the ccall marshalling.
    for bad in (0, -1)
        @test_throws ArgumentError IS.get_time_series(
            IS.SingleTimeSeries, component, "static"; len = bad)
        @test_throws ArgumentError IS.get_time_series(component, static_key; len = bad)
        @test_throws ArgumentError IS.get_time_series(
            IS.Deterministic, component, "forecast"; count = bad)
        @test_throws ArgumentError IS.get_time_series(
            IS.Deterministic, component, "forecast"; len = bad)
        @test_throws ArgumentError IS.get_time_series(
            component, forecast_key; count = bad)
    end
end

@testset "Test get_window by index is 1-based" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    interval = Dates.Hour(6)
    horizon_count = 24
    count = 3
    data = SortedDict(
        initial_time + (i - 1) * interval => collect(1.0:horizon_count) .* i
        for i in 1:count
    )
    forecast = IS.Deterministic(;
        name = "test",
        data = data,
        resolution = resolution,
        interval = interval,
    )

    @test IS.index_to_initial_time(forecast, 1) == initial_time
    @test IS.index_to_initial_time(forecast, count) ==
          initial_time + interval * (count - 1)

    first_window = IS.get_window(forecast, 1)
    @test first(TimeSeries.timestamp(first_window)) == initial_time
    @test TimeSeries.values(first_window) == data[initial_time]

    last_window = IS.get_window(forecast, IS.get_count(forecast))
    last_it = initial_time + interval * (count - 1)
    @test first(TimeSeries.timestamp(last_window)) == last_it
    @test TimeSeries.values(last_window) == data[last_it]

    @test_throws ArgumentError IS.get_window(forecast, 0)
    @test_throws ArgumentError IS.get_window(forecast, IS.get_count(forecast) + 1)
end

@testset "Test get_total_period with interval != resolution" begin
    initial_timestamp = Dates.DateTime("2020-09-01")
    # Two daily windows of 12 five-minute steps each.
    @test IS.get_total_period(
        initial_timestamp,
        2,
        Dates.Day(1),
        Dates.Hour(1),
        Dates.Minute(5),
    ) == Dates.Day(1) + Dates.Minute(55)
    # A single window spans only its own horizon.
    @test IS.get_total_period(
        initial_timestamp,
        1,
        Dates.Day(1),
        Dates.Hour(1),
        Dates.Minute(5),
    ) == Dates.Minute(55)
    # interval == resolution
    @test IS.get_total_period(
        initial_timestamp,
        2,
        Dates.Hour(1),
        Dates.Hour(24),
        Dates.Hour(1),
    ) == Dates.Hour(24)
end

@testset "Test forecast utils" begin
    @test_throws ErrorException IS.get_horizon_count(Dates.Hour(1), Dates.Minute(33))
end

@testset "Test batched adds through a context" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24

    make_values(count, index) = ones(count) * index
    IS.time_series_transaction(sys) do txn
        for i in 1:30
            forecast = IS.Deterministic(;
                data = SortedDict(
                    initial_time => make_values(horizon_count, i),
                    other_time => make_values(horizon_count, i),
                ),
                name = "ts_$(i)", resolution = resolution,
            )
            IS.add_time_series!(
                txn,
                component,
                forecast;
                features = Dict("model_year" => "high"),
            )
        end
    end
    ts_keys = IS.list_time_series_metadata(component)
    @test length(ts_keys) == 30
    actual_ts_data = Dict(IS.get_name(x) => x for x in ts_keys)
    for i in 1:30
        name = "ts_$(i)"
        @test haskey(actual_ts_data, name)
        key = actual_ts_data[name]
        ts = IS.get_time_series(component, key)
        @test ts isa IS.Deterministic
        data = IS.get_data(ts)
        @test !isempty(values(data))
        for val in values(data)
            @test val == make_values(horizon_count, i)
        end
    end
end

@testset "Test batched adds reject duplicates" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24
    forecast = IS.Deterministic(;
        data = SortedDict(
            initial_time => rand(10),
            other_time => rand(10),
        ),
        name = "ts", resolution = resolution,
    )

    # A duplicate anywhere in the batch rejects the whole batch.
    @test_throws ArgumentError IS.time_series_transaction(sys) do txn
        for year in ("high", "low", "high")
            IS.add_time_series!(
                txn,
                component,
                forecast;
                features = Dict("model_year" => year),
            )
        end
    end
    @test isempty(IS.list_time_series_metadata(component))

    @test_throws ArgumentError IS.time_series_transaction(sys) do txn
        for _ in 1:3
            IS.add_time_series!(txn, component, forecast)
        end
    end
    @test isempty(IS.list_time_series_metadata(component))
end

@testset "Test bulk addition of time series with transaction" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24

    make_values(count, index) = ones(count) * index
    IS.time_series_transaction(sys) do txn
        for i in 1:5
            forecast = IS.Deterministic(;
                data = SortedDict(
                    initial_time => make_values(horizon_count, i),
                    other_time => make_values(horizon_count, i),
                ),
                name = "ts_$(i)", resolution = resolution,
            )
            IS.add_time_series!(
                txn,
                component,
                forecast;
                features = Dict("model_year" => "high"),
            )
        end
    end
    ts_keys = IS.list_time_series_metadata(component)
    @test length(ts_keys) == 5
    actual_ts_data = Dict(IS.get_name(x) => x for x in ts_keys)
    for i in 1:5
        name = "ts_$(i)"
        @test haskey(actual_ts_data, name)
        key = actual_ts_data[name]
        ts = IS.get_time_series(component, key)
        @test ts isa IS.Deterministic
        data = IS.get_data(ts)
        @test !isempty(values(data))
        for val in values(data)
            @test val == make_values(horizon_count, i)
        end
    end
end

@testset "Test bulk addition of time series with transaction and error" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    other_time = initial_time + resolution
    name = "test"
    horizon_count = 24

    make_values(count, index) = ones(count) * index

    bystander = IS.Deterministic(;
        data = SortedDict(
            initial_time => rand(horizon_count),
            other_time => rand(horizon_count),
        ),
        name = "bystander", resolution = resolution,
    )
    IS.add_time_series!(sys, component, bystander)

    @test_throws(
        ArgumentError,
        IS.time_series_transaction(sys) do txn
            for i in 1:5
                if i < 5
                    name = "ts_$i"
                else
                    name = "ts_$(i - 1)"
                end
                forecast = IS.Deterministic(;
                    data = SortedDict(
                        initial_time => make_values(horizon_count, i),
                        other_time => make_values(horizon_count, i),
                    ),
                    name = name, resolution = resolution,
                )
                IS.add_time_series!(txn, component, forecast)
            end
        end,
    )
    ts_keys = IS.list_time_series_metadata(component)
    @test length(ts_keys) == 1
    key = ts_keys[1]
    @test IS.get_name(key) == "bystander"
    res = IS.get_time_series(component, key)
    @test res isa IS.Deterministic
    @test IS.get_data(res) == IS.get_data(bystander)
end

@testset "Test invalid normalization factors" begin
    sys = IS.SystemData()
    name = "Component1"
    component_val = 5
    component = IS.TestComponent(name, component_val)
    IS.add_component!(sys, component)

    dates = create_dates("2020-01-01T00:00:00", Dates.Hour(1), "2020-01-01T02:00:00")
    data = [0.0, 0.0, 0.0]
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    @test_throws ArgumentError IS.SingleTimeSeries(
        "val",
        ta;
        normalization_factor = IS.NormalizationTypes.MAX,
    )
    data = [1.1, 1.2, 1.3]
    ta = TimeSeries.TimeArray(dates, data, [IS.get_name(component)])
    @test_throws ArgumentError IS.SingleTimeSeries(
        "val",
        ta;
        normalization_factor = 0.0,
    )
end

@testset "Test normalization factor handling for forecasts" begin
    t1 = Dates.DateTime("2020-01-01T00:00:00")
    t2 = t1 + Dates.Hour(1)
    resolution = Dates.Hour(1)

    # 1.2: the positional Deterministic constructor must forward normalization_factor.
    user_data = SortedDict(t1 => [2.0, 4.0], t2 => [6.0, 8.0])
    positional = IS.Deterministic("test", user_data, resolution; normalization_factor = 2.0)
    kwarg = IS.Deterministic(;
        name = "test",
        data = user_data,
        resolution = resolution,
        normalization_factor = 2.0,
    )
    @test IS.get_data(positional) == IS.get_data(kwarg)
    @test IS.get_data(positional)[t1] == [1.0, 2.0]

    positional_max = IS.Deterministic(
        "test",
        user_data,
        resolution;
        normalization_factor = IS.NormalizationTypes.MAX,
    )
    kwarg_max = IS.Deterministic(;
        name = "test",
        data = user_data,
        resolution = resolution,
        normalization_factor = IS.NormalizationTypes.MAX,
    )
    @test IS.get_data(positional_max) == IS.get_data(kwarg_max)

    # 1.10: the caller's dictionary must never be mutated.
    @test user_data[t1] == [2.0, 4.0]
    @test user_data[t2] == [6.0, 8.0]

    # 3.4: MAX normalizes by the max across *all* windows, not per window.
    @test IS.get_data(kwarg_max)[t1] == [0.25, 0.5]
    @test IS.get_data(kwarg_max)[t2] == [0.75, 1.0]

    normalized = IS.Deterministic(;
        name = "test",
        data = SortedDict(t1 => [1.0, 2.0], t2 => [4.0, 8.0]),
        resolution = resolution,
        normalization_factor = IS.NormalizationTypes.MAX,
    )
    @test IS.get_data(normalized)[t1] == [0.125, 0.25]
    @test IS.get_data(normalized)[t2] == [0.5, 1.0]

    # 1.3: MAX must work on matrix windows (Probabilistic / Scenarios).
    matrix_data = SortedDict(
        t1 => [1.0 2.0; 3.0 4.0],
        t2 => [5.0 6.0; 7.0 8.0],
    )
    prob = IS.Probabilistic(;
        name = "test",
        data = matrix_data,
        percentiles = [0.5, 0.9],
        resolution = resolution,
        normalization_factor = IS.NormalizationTypes.MAX,
    )
    @test IS.get_data(prob)[t2] == [5.0 6.0; 7.0 8.0] ./ 8.0
    scenarios = IS.Scenarios(;
        name = "test",
        data = matrix_data,
        scenario_count = 2,
        resolution = resolution,
        normalization_factor = IS.NormalizationTypes.MAX,
    )
    @test IS.get_data(scenarios)[t1] == [1.0 2.0; 3.0 4.0] ./ 8.0

    # 1.10 again, for the matrix forms.
    scenarios2 = IS.Scenarios(;
        name = "test",
        data = matrix_data,
        scenario_count = 2,
        resolution = resolution,
        normalization_factor = 2.0,
    )
    @test IS.get_data(scenarios2)[t1] == [0.5 1.0; 1.5 2.0]
    @test matrix_data[t1] == [1.0 2.0; 3.0 4.0]
    @test matrix_data[t2] == [5.0 6.0; 7.0 8.0]
end

"""
Create a system with two SingleTimeSeries and two Deterministic time series,
two resolutions each. One component bystander.
"""
function setup_for_multi_resolution_tests()
    sys = IS.SystemData()
    name = "Component1"
    sts_name = "test_sts"
    f_name = "test_det"
    component = IS.TestComponent(name, 1)
    IS.add_component!(sys, component)
    IS.add_component!(sys, IS.TestComponent("bystander", 2))

    initial_time = Dates.DateTime("2020-09-01")
    resolution1 = Dates.Minute(5)
    length1 = 25
    data1 = TimeSeries.TimeArray(
        range(initial_time; length = length1, step = resolution1),
        rand(length1),
    )
    sts1 = IS.SingleTimeSeries(; data = data1, name = sts_name)

    resolution2 = Dates.Minute(10)
    length2 = 13
    data2 = TimeSeries.TimeArray(
        range(initial_time; length = length2, step = resolution2),
        rand(length2),
    )
    sts2 = IS.SingleTimeSeries(; data = data2, name = sts_name)

    IS.add_time_series!(sys, component, sts1)
    IS.add_time_series!(sys, component, sts2)

    other_time1 = initial_time + resolution1
    horizon_count1 = 24
    data1 =
        SortedDict(
            initial_time => rand(horizon_count1),
            other_time1 => rand(horizon_count1),
        )
    forecast1 = IS.Deterministic(; data = data1, name = f_name, resolution = resolution1)

    other_time2 = initial_time + resolution2
    horizon_count2 = 12
    data2 =
        SortedDict(
            initial_time => rand(horizon_count2),
            other_time2 => rand(horizon_count2),
        )
    forecast2 = IS.Deterministic(; data = data2, name = f_name, resolution = resolution2)

    IS.add_time_series!(sys, component, forecast1)
    IS.add_time_series!(sys, component, forecast2)

    return (
        system = sys,
        component = component,
        initial_time = initial_time,
        sts_name = sts_name,
        f_name = f_name,
        resolution1 = resolution1,
        resolution2 = resolution2,
        sts1 = sts1,
        sts2 = sts2,
        forecast1 = forecast1,
        forecast2 = forecast2,
    )
end

@testset "Test SingleTimeSeries with multiple resolutions" begin
    params = setup_for_multi_resolution_tests()
    data1 = IS.get_data(params.sts1)
    data2 = IS.get_data(params.sts2)
    component = params.component
    ts_name = params.sts_name
    resolution1 = params.resolution1
    resolution2 = params.resolution2
    ts1 = params.sts1
    ts2 = params.sts2
    @test IS.get_data(
        IS.get_time_series(
            IS.SingleTimeSeries,
            component,
            ts_name;
            resolution = resolution1,
        ),
    ) ==
          IS.get_data(ts1)
    @test IS.get_data(
        IS.get_time_series(
            IS.SingleTimeSeries,
            component,
            ts_name;
            resolution = resolution2,
        ),
    ) ==
          IS.get_data(ts2)
    @test_throws ArgumentError IS.get_time_series(IS.SingleTimeSeries, component, ts_name)
    @test_throws ArgumentError IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        ts_name;
        resolution = Dates.Minute(1),
    )

    @test IS.has_time_series(component, ts_name; resolution = resolution1)
    @test IS.has_time_series(component, ts_name; resolution = resolution2)
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        resolution = resolution1,
    )
    @test IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        resolution = resolution2,
    )
    @test !IS.has_time_series(
        component,
        IS.SingleTimeSeries,
        ts_name;
        resolution = Dates.Minute(1),
    )

    @test IS.get_time_series_array(
        IS.SingleTimeSeries,
        component,
        ts_name;
        resolution = resolution1,
    ) == data1
    @test IS.get_time_series_values(
        IS.SingleTimeSeries,
        component,
        ts_name;
        resolution = resolution1,
    ) == TimeSeries.values(data1)
    @test IS.get_time_series_timestamps(
        IS.SingleTimeSeries,
        component,
        ts_name;
        resolution = resolution1,
    ) == TimeSeries.timestamp(data1)

    ts_multiple = collect(
        IS.get_time_series_multiple(
            component;
            type = IS.SingleTimeSeries,
            name = ts_name,
            resolution = resolution1,
        ),
    )
    @test length(ts_multiple) == 1
    @test IS.get_data(ts_multiple[1]) == IS.get_data(params.sts1)
    @test isempty(
        collect(
            IS.get_time_series_multiple(
                component;
                type = IS.SingleTimeSeries,
                name = ts_name,
                resolution = Dates.Minute(1),
            ),
        ),
    )
    @test length(
        IS.list_time_series_metadata(component; time_series_type = IS.SingleTimeSeries),
    ) == 2
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.SingleTimeSeries,
            resolution = resolution1,
        ),
    ) == 1
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.SingleTimeSeries,
            name = ts_name,
            resolution = resolution2,
        ),
    ) == 1
end

@testset "Test Deterministic with multiple resolutions" begin
    params = setup_for_multi_resolution_tests()
    data1 = IS.get_data(params.forecast1)
    data2 = IS.get_data(params.forecast2)
    component = params.component
    f_name = params.f_name
    initial_time = params.initial_time
    resolution1 = params.resolution1
    resolution2 = params.resolution2
    f1 = params.forecast1
    f2 = params.forecast2
    @test IS.get_data(
        IS.get_time_series(
            IS.Deterministic,
            component,
            f_name;
            resolution = resolution1,
        ),
    ) ==
          IS.get_data(f1)
    @test IS.get_data(
        IS.get_time_series(
            IS.Deterministic,
            component,
            f_name;
            resolution = resolution2,
        ),
    ) ==
          IS.get_data(f2)
    @test_throws ArgumentError IS.get_time_series(IS.Deterministic, component, f_name)
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        f_name;
        resolution = Dates.Minute(1),
    )

    @test IS.has_time_series(component, f_name; resolution = resolution1)
    @test IS.has_time_series(component, f_name; resolution = resolution2)
    @test IS.has_time_series(
        component,
        IS.Deterministic,
        f_name;
        resolution = resolution1,
    )
    @test IS.has_time_series(
        component,
        IS.Deterministic,
        f_name;
        resolution = resolution2,
    )
    @test !IS.has_time_series(
        component,
        IS.Deterministic,
        f_name;
        resolution = Dates.Minute(1),
    )

    fdata = IS.get_time_series_array(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution1,
    )
    @test IS.get_time_series_array(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution1,
    ) == IS.get_time_series_array(component, f1; start_time = initial_time)
    @test IS.get_time_series_values(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution1,
    ) == TimeSeries.values(
        IS.get_time_series_array(component, f1; start_time = initial_time),
    )
    @test IS.get_time_series_timestamps(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution1,
    ) == TimeSeries.timestamp(
        IS.get_time_series_array(component, f1; start_time = initial_time),
    )

    ts_multiple = collect(
        IS.get_time_series_multiple(
            component;
            type = IS.Deterministic,
            name = f_name,
            resolution = resolution1,
        ),
    )
    @test length(ts_multiple) == 1
    @test IS.get_data(ts_multiple[1]) == IS.get_data(f1)
    @test isempty(
        collect(
            IS.get_time_series_multiple(
                component;
                type = IS.Deterministic,
                name = f_name,
                resolution = Dates.Minute(1),
            ),
        ),
    )
    @test length(
        IS.list_time_series_metadata(component; time_series_type = IS.Deterministic),
    ) == 2
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.Deterministic,
            resolution = resolution1,
        ),
    ) == 1
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.Deterministic,
            name = f_name,
            resolution = resolution2,
        ),
    ) == 1
end

# A component carrying two `Deterministic` forecasts that share name/resolution/features
# and differ only by `interval`. The store's uniqueness key includes `interval`, so the
# pair coexists and every query below must disambiguate on it.
function setup_for_multi_interval_tests(; f_name = "test_det", horizon_count = 24)
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 1)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Minute(5)

    # Forecast with hourly interval (windows every hour)
    interval1 = Dates.Hour(1)
    other_time1 = initial_time + interval1
    data1 =
        SortedDict(
            initial_time => rand(horizon_count),
            other_time1 => rand(horizon_count),
        )
    forecast1 = IS.Deterministic(;
        data = data1,
        name = f_name,
        resolution = resolution,
        interval = interval1,
    )

    # Forecast with daily interval (windows every day)
    interval2 = Dates.Day(1)
    other_time2 = initial_time + interval2
    data2 =
        SortedDict(
            initial_time => rand(horizon_count),
            other_time2 => rand(horizon_count),
        )
    forecast2 = IS.Deterministic(;
        data = data2,
        name = f_name,
        resolution = resolution,
        interval = interval2,
    )

    IS.add_time_series!(sys, component, forecast1)
    IS.add_time_series!(sys, component, forecast2)

    return (
        system = sys,
        component = component,
        initial_time = initial_time,
        f_name = f_name,
        resolution = resolution,
        interval1 = interval1,
        interval2 = interval2,
        forecast1 = forecast1,
        forecast2 = forecast2,
    )
end

@testset "Test Deterministic with multiple intervals" begin
    params = setup_for_multi_interval_tests()
    component = params.component
    f_name = params.f_name
    initial_time = params.initial_time
    resolution = params.resolution
    interval1 = params.interval1
    interval2 = params.interval2
    f1 = params.forecast1
    f2 = params.forecast2

    # Retrieving by interval returns correct data
    @test IS.get_data(
        IS.get_time_series(
            IS.Deterministic,
            component,
            f_name;
            resolution = resolution,
            interval = interval1,
        ),
    ) == IS.get_data(f1)
    @test IS.get_data(
        IS.get_time_series(
            IS.Deterministic,
            component,
            f_name;
            resolution = resolution,
            interval = interval2,
        ),
    ) == IS.get_data(f2)

    # Without interval, ambiguous query throws
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution,
    )

    # Non-existent interval throws
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution,
        interval = Dates.Minute(1),
    )

    # has_time_series with interval
    @test IS.has_time_series(
        component,
        IS.Deterministic,
        f_name;
        resolution = resolution,
        interval = interval1,
    )
    @test IS.has_time_series(
        component,
        IS.Deterministic,
        f_name;
        resolution = resolution,
        interval = interval2,
    )
    @test !IS.has_time_series(
        component,
        IS.Deterministic,
        f_name;
        resolution = resolution,
        interval = Dates.Minute(1),
    )

    # get_time_series_array with interval
    @test IS.get_time_series_array(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution,
        interval = interval1,
    ) == IS.get_time_series_array(component, f1; start_time = initial_time)
    @test IS.get_time_series_array(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution,
        interval = interval2,
    ) == IS.get_time_series_array(component, f2; start_time = initial_time)

    # get_time_series_values with interval
    @test IS.get_time_series_values(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution,
        interval = interval1,
    ) == TimeSeries.values(
        IS.get_time_series_array(component, f1; start_time = initial_time),
    )

    # get_time_series_timestamps with interval
    @test IS.get_time_series_timestamps(
        IS.Deterministic,
        component,
        f_name;
        resolution = resolution,
        interval = interval1,
    ) == TimeSeries.timestamp(
        IS.get_time_series_array(component, f1; start_time = initial_time),
    )

    # get_time_series_multiple with interval
    ts_multiple = collect(
        IS.get_time_series_multiple(
            component;
            type = IS.Deterministic,
            name = f_name,
            interval = interval1,
        ),
    )
    @test length(ts_multiple) == 1
    @test IS.get_data(ts_multiple[1]) == IS.get_data(f1)

    ts_multiple_all = collect(
        IS.get_time_series_multiple(
            component;
            type = IS.Deterministic,
            name = f_name,
        ),
    )
    @test length(ts_multiple_all) == 2

    @test isempty(
        collect(
            IS.get_time_series_multiple(
                component;
                type = IS.Deterministic,
                name = f_name,
                interval = Dates.Minute(1),
            ),
        ),
    )

    # list_time_series_metadata with interval
    @test length(
        IS.list_time_series_metadata(component; time_series_type = IS.Deterministic),
    ) == 2
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.Deterministic,
            interval = interval1,
        ),
    ) == 1
    @test length(
        IS.list_time_series_metadata(
            component;
            time_series_type = IS.Deterministic,
            name = f_name,
            interval = interval2,
        ),
    ) == 1
end

@testset "Test DeterministicSingleTimeSeries with multiple resolutions" begin
    params = setup_for_multi_resolution_tests()
    for _ in 1:2
        IS.transform_single_time_series!(
            params.system,
            IS.DeterministicSingleTimeSeries,
            Dates.Hour(2),
            params.resolution1;
            resolution = params.resolution1,
        )

        counts = IS.get_time_series_counts(params.system)
        @test counts.components_with_time_series == 1
        @test counts.supplemental_attributes_with_time_series == 0
        @test counts.static_time_series_count == 2
        @test counts.forecast_count == 3

        @test IS.has_time_series(
            params.component,
            IS.DeterministicSingleTimeSeries,
            params.sts_name,
            resolution = params.resolution1,
        )
        @test _is_deterministic(
            IS.get_time_series(
                IS.DeterministicSingleTimeSeries,
                params.component,
                params.sts_name;
                resolution = params.resolution1,
            ),
        )

        # The original should still be readable.
        @test IS.has_time_series(
            params.component,
            IS.SingleTimeSeries,
            params.sts_name,
            resolution = params.resolution1,
        )
        @test IS.get_data(
            IS.get_time_series(
                IS.SingleTimeSeries,
                params.component,
                params.sts_name;
                resolution = params.resolution1,
            ),
        ) ==
              IS.get_data(params.sts1)
        @test IS.get_data(
            IS.get_time_series(
                IS.Deterministic,
                params.component,
                params.f_name;
                resolution = params.resolution1,
            ),
        ) == IS.get_data(params.forecast1)
    end
end

@testset "Test Deterministic retrieval with multiple intervals" begin
    params = setup_for_multi_interval_tests(;
        f_name = "max_active_power",
        horizon_count = 12,
    )
    component = params.component
    f_name = params.f_name
    interval1 = params.interval1
    interval2 = params.interval2
    f1 = params.forecast1
    f2 = params.forecast2
    horizon_count = length(first(values(IS.get_data(f1))))

    # Retrieve by interval returns correct data
    ts1 = IS.get_time_series(
        IS.Deterministic,
        component,
        f_name;
        interval = interval1,
    )
    @test IS.get_interval(ts1) == interval1
    @test IS.get_data(ts1) == IS.get_data(f1)

    ts2 = IS.get_time_series(
        IS.Deterministic,
        component,
        f_name;
        interval = interval2,
    )
    @test IS.get_interval(ts2) == interval2
    @test IS.get_data(ts2) == IS.get_data(f2)

    # Without interval, ambiguous query throws
    @test_throws ArgumentError IS.get_time_series(
        IS.Deterministic,
        component,
        f_name,
    )

    # get_time_series_array with interval
    ta1 = IS.get_time_series_array(
        IS.Deterministic,
        component,
        f_name;
        interval = interval1,
    )
    @test length(ta1) == horizon_count
    @test_throws ArgumentError IS.get_time_series_array(
        IS.Deterministic,
        component,
        f_name,
    )

    # get_time_series_values with interval
    vals = IS.get_time_series_values(
        IS.Deterministic,
        component,
        f_name;
        interval = interval1,
    )
    @test vals == TimeSeries.values(ta1)
    @test_throws ArgumentError IS.get_time_series_values(
        IS.Deterministic,
        component,
        f_name,
    )

    # get_time_series_timestamps with interval
    ts_stamps = IS.get_time_series_timestamps(
        IS.Deterministic,
        component,
        f_name;
        interval = interval2,
    )
    @test length(ts_stamps) == horizon_count
    @test_throws ArgumentError IS.get_time_series_timestamps(
        IS.Deterministic,
        component,
        f_name,
    )
end

@testset "Test DeterministicSingleTimeSeries with multiple intervals" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 1)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Minute(5)
    sts_length = 288  # 24 hours at 5-min resolution
    sts_data = TimeSeries.TimeArray(
        range(initial_time; length = sts_length, step = resolution),
        rand(sts_length),
    )
    sts_name = "test_sts"
    sts = IS.SingleTimeSeries(; data = sts_data, name = sts_name)
    IS.add_time_series!(sys, component, sts)

    horizon = Dates.Hour(1)
    interval1 = Dates.Minute(30)
    interval2 = Dates.Hour(1)
    horizon_count = div(Dates.Millisecond(horizon), Dates.Millisecond(resolution))

    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval1;
        delete_existing = false,
    )
    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        horizon,
        interval2;
        delete_existing = false,
    )

    # Both transforms exist
    @test IS.has_time_series(
        component,
        IS.DeterministicSingleTimeSeries,
        sts_name;
        interval = interval1,
    )
    @test IS.has_time_series(
        component,
        IS.DeterministicSingleTimeSeries,
        sts_name;
        interval = interval2,
    )

    # Retrieve by interval: the read materializes a Deterministic (DST is a
    # fieldless query marker), so check identity via get_interval, not isa.
    ts1 = IS.get_time_series(
        IS.DeterministicSingleTimeSeries,
        component,
        sts_name;
        interval = interval1,
    )
    @test _is_deterministic(ts1)
    @test IS.get_interval(ts1) == interval1

    ts2 = IS.get_time_series(
        IS.DeterministicSingleTimeSeries,
        component,
        sts_name;
        interval = interval2,
    )
    @test _is_deterministic(ts2)
    @test IS.get_interval(ts2) == interval2

    # Without interval, ambiguous query throws
    @test_throws ArgumentError IS.get_time_series(
        IS.DeterministicSingleTimeSeries,
        component,
        sts_name,
    )

    # First window of both views matches the STS's first horizon of values
    sts_values = TimeSeries.values(sts_data)
    windows1 = IS.get_data(ts1)
    windows2 = IS.get_data(ts2)
    @test windows1[initial_time] == sts_values[1:horizon_count]
    @test windows2[initial_time] == sts_values[1:horizon_count]

    # Second window starts one interval in, per view
    @test collect(keys(windows1))[2] == initial_time + interval1
    @test collect(keys(windows2))[2] == initial_time + interval2

    # Original SingleTimeSeries still accessible
    @test IS.has_time_series(component, IS.SingleTimeSeries, sts_name)
    @test IS.get_data(
        IS.get_time_series(IS.SingleTimeSeries, component, sts_name),
    ) == IS.get_data(sts)
end

@testset "Test ForecastCache with multiple intervals" begin
    params = setup_for_multi_interval_tests()
    component = params.component
    f_name = params.f_name
    initial_time = params.initial_time
    interval1 = params.interval1
    interval2 = params.interval2
    f1 = params.forecast1
    f2 = params.forecast2

    horizon_count = length(first(values(IS.get_data(f1))))

    # Cache with interval1 returns interval1 data
    cache1 = IS.ForecastCache(
        IS.Deterministic,
        component,
        f_name;
        start_time = initial_time,
        horizon_count = horizon_count,
        interval = interval1,
    )
    ta1 = IS.get_time_series_array!(cache1, initial_time)
    expected_vals1 = IS.get_data(f1)[initial_time]
    @test TimeSeries.values(ta1) == expected_vals1

    # Cache with interval2 returns interval2 data
    cache2 = IS.ForecastCache(
        IS.Deterministic,
        component,
        f_name;
        start_time = initial_time,
        horizon_count = horizon_count,
        interval = interval2,
    )
    ta2 = IS.get_time_series_array!(cache2, initial_time)
    expected_vals2 = IS.get_data(f2)[initial_time]
    @test TimeSeries.values(ta2) == expected_vals2

    # Values from different intervals are different
    @test expected_vals1 != expected_vals2

    # Cache without interval throws on ambiguous data
    @test_throws ArgumentError IS.ForecastCache(
        IS.Deterministic,
        component,
        f_name;
        start_time = initial_time,
        horizon_count = horizon_count,
    )

    # make_time_series_cache with interval works
    cache3 = IS.make_time_series_cache(
        IS.Deterministic,
        component,
        f_name,
        initial_time,
        horizon_count;
        interval = interval1,
    )
    ta3 = IS.get_time_series_array!(cache3, initial_time)
    @test TimeSeries.values(ta3) == expected_vals1
end

@testset "Test ForecastCache with multiple resolutions" begin
    params = setup_for_multi_resolution_tests()
    component = params.component
    f_name = params.f_name
    initial_time = params.initial_time
    resolution1 = params.resolution1
    resolution2 = params.resolution2
    f1 = params.forecast1
    f2 = params.forecast2

    horizon_count1 = length(first(values(IS.get_data(f1))))
    horizon_count2 = length(first(values(IS.get_data(f2))))

    # Cache with resolution1 returns resolution1 data
    cache1 = IS.ForecastCache(
        IS.Deterministic,
        component,
        f_name;
        start_time = initial_time,
        horizon_count = horizon_count1,
        resolution = resolution1,
    )
    ta1 = IS.get_time_series_array!(cache1, initial_time)
    expected_vals1 = IS.get_data(f1)[initial_time]
    @test TimeSeries.values(ta1) == expected_vals1

    # Cache with resolution2 returns resolution2 data
    cache2 = IS.ForecastCache(
        IS.Deterministic,
        component,
        f_name;
        start_time = initial_time,
        horizon_count = horizon_count2,
        resolution = resolution2,
    )
    ta2 = IS.get_time_series_array!(cache2, initial_time)
    expected_vals2 = IS.get_data(f2)[initial_time]
    @test TimeSeries.values(ta2) == expected_vals2

    # Values from different resolutions are different
    @test expected_vals1 != expected_vals2

    # Cache without resolution throws on ambiguous data
    @test_throws ArgumentError IS.ForecastCache(
        IS.Deterministic,
        component,
        f_name;
        start_time = initial_time,
        horizon_count = horizon_count1,
    )

    # make_time_series_cache with resolution works
    cache3 = IS.make_time_series_cache(
        IS.Deterministic,
        component,
        f_name,
        initial_time,
        horizon_count1;
        resolution = resolution1,
    )
    ta3 = IS.get_time_series_array!(cache3, initial_time)
    @test TimeSeries.values(ta3) == expected_vals1
end

@testset "Test StaticTimeSeriesCache with multiple resolutions" begin
    params = setup_for_multi_resolution_tests()
    component = params.component
    sts_name = params.sts_name
    initial_time = params.initial_time
    resolution1 = params.resolution1
    resolution2 = params.resolution2
    sts1 = params.sts1
    sts2 = params.sts2

    # Cache with resolution1 returns resolution1 data
    cache1 = IS.StaticTimeSeriesCache(
        IS.SingleTimeSeries,
        component,
        sts_name;
        start_time = initial_time,
        resolution = resolution1,
    )
    ta1 = IS.get_time_series_array!(cache1, initial_time)
    expected_vals1 = TimeSeries.values(IS.get_data(sts1))[1:1]
    @test TimeSeries.values(ta1) == expected_vals1

    # Cache with resolution2 returns resolution2 data
    cache2 = IS.StaticTimeSeriesCache(
        IS.SingleTimeSeries,
        component,
        sts_name;
        start_time = initial_time,
        resolution = resolution2,
    )
    ta2 = IS.get_time_series_array!(cache2, initial_time)
    expected_vals2 = TimeSeries.values(IS.get_data(sts2))[1:1]
    @test TimeSeries.values(ta2) == expected_vals2

    # Values from different resolutions are different
    @test expected_vals1 != expected_vals2

    # Cache without resolution throws on ambiguous data
    @test_throws ArgumentError IS.StaticTimeSeriesCache(
        IS.SingleTimeSeries,
        component,
        sts_name;
        start_time = initial_time,
    )

    # make_time_series_cache with resolution works
    cache3 = IS.make_time_series_cache(
        IS.SingleTimeSeries,
        component,
        sts_name,
        initial_time,
        1;
        resolution = resolution1,
    )
    ta3 = IS.get_time_series_array!(cache3, initial_time)
    @test TimeSeries.values(ta3) == expected_vals1
end

@testset "Test removals of time series with multiple resolutions" begin
    params = setup_for_multi_resolution_tests()
    for (ts_type, ts_name) in
        zip((IS.SingleTimeSeries, IS.Deterministic), (params.sts_name, params.f_name))
        @test IS.has_time_series(
            params.component,
            ts_type,
            ts_name,
            resolution = params.resolution1,
        )
        @test IS.has_time_series(
            params.component,
            ts_type,
            ts_name,
            resolution = params.resolution2,
        )
        IS.remove_time_series!(
            params.system,
            ts_type,
            params.component,
            ts_name;
            resolution = params.resolution1,
        )
        @test !IS.has_time_series(
            params.component,
            ts_type,
            ts_name;
            resolution = params.resolution1,
        )
        @test IS.has_time_series(
            params.component,
            ts_type,
            ts_name,
            resolution = params.resolution2,
        )
        IS.remove_time_series!(
            params.system,
            ts_type;
            resolution = params.resolution2,
        )
        @test !IS.has_time_series(params.component, ts_type)
    end
    @test !IS.has_time_series(params.component)
end

@testset "Remove time series on supplemental attribute" begin
    for by_metadata in (false, true)
        sys = IS.SystemData()
        name = "Component1"
        component = IS.TestComponent(name, 5)
        IS.add_component!(sys, component)
        attr = IS.TestSupplemental(; value = 3.0)
        IS.add_supplemental_attribute!(sys, component, attr)

        initial_time = Dates.DateTime("2020-09-01")
        resolution = Dates.Hour(1)
        data = TimeSeries.TimeArray(
            range(initial_time; length = 12, step = resolution),
            ones(12),
        )
        ts_name = "test"
        data = IS.SingleTimeSeries(; data = data, name = ts_name)
        IS.add_time_series!(sys, attr, data)
        all_metadata = IS.list_time_series_metadata(
            attr;
            time_series_type = IS.SingleTimeSeries,
        )
        @test isempty(
            IS.list_time_series_metadata(
                component;
                time_series_type = IS.SingleTimeSeries,
            ),
        )
        @test length(all_metadata) == 1
        if by_metadata
            IS.remove_time_series!(sys, attr, all_metadata[1])
        else
            IS.remove_time_series!(sys, IS.SingleTimeSeries, attr, ts_name)
        end
        @test isempty(
            IS.list_time_series_metadata(
                attr;
                time_series_type = IS.SingleTimeSeries,
            ),
        )
    end
end

@testset "Test a mis-shaped Deterministic read is named, not a BoundsError" begin
    # A Deterministic's decoded values are the (horizon_count, count) matrix whose
    # columns are its windows.
    @test IS._check_deterministic_window_shape(zeros(4, 3), "fine", "f64") === nothing

    # A higher-rank array is a row whose element_type did not decode to the values
    # it was packed from. Slicing a column off it would raise a bare BoundsError
    # that says nothing about why.
    err = try
        IS._check_deterministic_window_shape(zeros(2, 4, 3), "bad", "piecewise_step")
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    msg = sprint(showerror, err)
    @test occursin("bad", msg)
    @test occursin("3-dimensional", msg)
    @test occursin("piecewise_step", msg)
end

@testset "Test removal of SingleTimeSeries attached to a DeterministicSingleTimeSeries" begin
    sys = IS.SystemData()
    name = "Component1"
    component = IS.TestComponent(name, 5)
    component2 = IS.TestComponent("Component2", 3)
    IS.add_component!(sys, component)
    IS.add_component!(sys, component2)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    data = TimeSeries.TimeArray(
        range(initial_time; length = 12, step = resolution),
        ones(12),
    )
    ts_name = "test"
    data = IS.SingleTimeSeries(; data = data, name = ts_name)
    IS.add_time_series!(sys, component, data)
    IS.add_time_series!(sys, component2, data)

    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(2),
        resolution;
        resolution = resolution,
    )
    @test IS.has_time_series(component, IS.SingleTimeSeries, ts_name)
    @test IS.has_time_series(component, IS.DeterministicSingleTimeSeries, ts_name)
    @test IS.has_time_series(component2, IS.SingleTimeSeries, ts_name)
    @test IS.has_time_series(component2, IS.DeterministicSingleTimeSeries, ts_name)

    # the derived forecast must go before its backing SingleTimeSeries; once both are gone,
    # the underlying array survives because component still references it
    mgr = IS.get_time_series_manager(component2)
    @test !isnothing(mgr)
    IS.remove_time_series!(mgr, IS.DeterministicSingleTimeSeries, component2, ts_name)
    # so that we can test removing just the SingleTimeSeries from the other component
    IS.remove_time_series!(mgr, IS.SingleTimeSeries, component2, ts_name)

    metadata = IS.list_time_series_metadata(
        component;
        time_series_type = IS.SingleTimeSeries,
        name = ts_name,
        resolution = resolution,
    )
    @assert length(metadata) == 1
    @test_throws(ArgumentError, IS.remove_time_series!(sys, component, metadata[1]))
    @test_throws(
        ArgumentError,
        IS.remove_time_series!(sys, IS.SingleTimeSeries, component, ts_name)
    )
    @test IS.has_time_series(component, IS.SingleTimeSeries, ts_name)
    @test IS.has_time_series(component, IS.DeterministicSingleTimeSeries, ts_name)

    IS.remove_time_series!(sys, IS.DeterministicSingleTimeSeries, component, ts_name)
    IS.remove_time_series!(sys, IS.SingleTimeSeries, component, ts_name)
    @test !IS.has_time_series(component, IS.SingleTimeSeries, ts_name)
    @test !IS.has_time_series(component, IS.DeterministicSingleTimeSeries, ts_name)
end

@testset "Test removal order: DeterministicSingleTimeSeries before SingleTimeSeries" begin
    sys = IS.SystemData()
    component1 = IS.TestComponent("Component1", 5)
    component2 = IS.TestComponent("Component2", 3)
    IS.add_component!(sys, component1)
    IS.add_component!(sys, component2)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    data = TimeSeries.TimeArray(
        range(initial_time; length = 12, step = resolution),
        ones(12),
    )
    ts_name = "test"
    data = IS.SingleTimeSeries(; data = data, name = ts_name)
    IS.add_time_series!(sys, component1, data)
    IS.add_time_series!(sys, component2, data)

    IS.transform_single_time_series!(
        sys,
        IS.DeterministicSingleTimeSeries,
        Dates.Hour(2),
        resolution;
        resolution = resolution,
    )
    @test IS.has_time_series(component1, IS.SingleTimeSeries, ts_name)
    @test IS.has_time_series(component1, IS.DeterministicSingleTimeSeries, ts_name)
    @test IS.has_time_series(component2, IS.SingleTimeSeries, ts_name)
    @test IS.has_time_series(component2, IS.DeterministicSingleTimeSeries, ts_name)
    mgr = IS.get_time_series_manager(component1)
    @test !isnothing(mgr)
    # removing all from one component is fine, as long as another still has the SingleTimeSeries
    IS.clear_time_series!(mgr, component1)
    # can't remove just the SingleTimeSeries from the other component
    @test_throws(
        ArgumentError,
        IS.remove_time_series!(sys, IS.SingleTimeSeries, component2, ts_name)
    )
    # but removing both is ok.
    IS.clear_time_series!(mgr, component2)
end

@testset "Test early validation of time series data types in Deterministic constructor" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    # Test 1: Vector{Any} should be caught early
    data_any = Dict(
        initial_time => Any[1.0, 2, 3.0],
        initial_time + resolution => Any[4, 5.0, 6],
    )
    @test_throws ArgumentError IS.Deterministic(
        name = "test",
        data = data_any,
        resolution = resolution,
    )
    try
        IS.Deterministic(; name = "test", data = data_any, resolution = resolution)
    catch e
        @test e isa ArgumentError
        @test occursin("non-concrete element type", e.msg)
        @test occursin("Supported types:", e.msg)
    end

    # Test 2: Unsupported concrete type should be caught early
    struct TestUnsupportedTypeInConstructor
        value::Int
    end
    data_custom = Dict(
        initial_time =>
            [TestUnsupportedTypeInConstructor(1), TestUnsupportedTypeInConstructor(2)],
        initial_time + resolution =>
            [TestUnsupportedTypeInConstructor(3), TestUnsupportedTypeInConstructor(4)],
    )
    @test_throws ArgumentError IS.Deterministic(
        name = "test",
        data = data_custom,
        resolution = resolution,
    )
    try
        IS.Deterministic(; name = "test", data = data_custom, resolution = resolution)
    catch e
        @test e isa ArgumentError
        @test occursin("unsupported element type", e.msg)
        @test occursin("Supported types:", e.msg)
    end

    # Test 3: Supported types should work fine
    data_float = Dict(
        initial_time => [1.0, 2.0, 3.0],
        initial_time + resolution => [4.0, 5.0, 6.0],
    )
    det = IS.Deterministic(; name = "test", data = data_float, resolution = resolution)
    @test det isa IS.Deterministic
    @test IS.get_name(det) == "test"
end

@testset "Test validation rejects arbitrary SortedDict types" begin
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)

    # Test: Arbitrary SortedDict (not SortedDict{DateTime, Vector{T}}) should be rejected
    # For example, SortedDict{String, Vector{Float64}} is not supported
    data_wrong_key = SortedDict{String, Vector{Float64}}(
        "key1" => [1.0, 2.0, 3.0],
        "key2" => [4.0, 5.0, 6.0],
    )
    @test_throws ArgumentError IS.Deterministic(
        name = "test",
        data = data_wrong_key,
        resolution = resolution,
    )
end

@testset "Test Deterministic with NTuple payload" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)

    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    interval = Dates.Hour(1)
    horizon_count = 24
    name = "test_tuples"
    data = SortedDict{Dates.DateTime, Vector{NTuple{2, Float64}}}(
        initial_time + interval * (w - 1) =>
            [(Float64(w), Float64(w + i)) for i in 1:horizon_count] for w in 1:3
    )
    det = IS.Deterministic(name, data, resolution, interval)
    @test typeof(det) === IS.Deterministic{NTuple{2, Float64}, 1}
    IS.add_time_series!(sys, component, det)

    # Full read round-trips every window with tuple values intact.
    read_full = IS.get_time_series(IS.Deterministic, component, name)
    @test typeof(read_full) === IS.Deterministic{NTuple{2, Float64}, 1}
    @test IS.get_data(read_full) == data

    # Sliced read returns the selected window.
    start_time = initial_time + interval
    read_one = IS.get_time_series(
        IS.Deterministic,
        component,
        name;
        start_time = start_time,
        count = 1,
    )
    @test collect(keys(IS.get_data(read_one))) == [start_time]
    @test IS.get_data(read_one)[start_time] == data[start_time]

    # The by-window reader decodes tuple windows too.
    reader = IS.build_forecast_reader(
        sys,
        IS.Deterministic;
        resolution = resolution,
        name = name,
    )
    @test length(reader) == 1
    IS.read_forecast_window!(reader, start_time)
    window = IS.get_forecast_window(reader, 1)
    @test window == data[start_time]
end

@testset "Test time series content hash and sharing" begin
    sys = IS.SystemData()
    c1 = IS.TestComponent("c1", 5)
    c2 = IS.TestComponent("c2", 5)
    c3 = IS.TestComponent("c3", 5)
    foreach(c -> IS.add_component!(sys, c), (c1, c2, c3))

    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Hour(1)
    shared = ones(48)
    mk(vals) = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(initial_time; length = length(vals), step = resolution), vals),
        name = "load")

    k1 = IS.add_time_series!(sys, c1, mk(copy(shared)))
    k2 = IS.add_time_series!(sys, c2, mk(copy(shared)))      # identical -> deduped
    k3 = IS.add_time_series!(sys, c3, mk(collect(1.0:48.0))) # distinct array

    h1 = IS.get_time_series_hash(c1, k1)
    h2 = IS.get_time_series_hash(c2, k2)
    h3 = IS.get_time_series_hash(c3, k3)

    # Hashes identify the stored array: shared data hashes equal, distinct differs.
    @test typeof(h1) === String
    @test length(h1) == 64
    @test h1 == h2
    @test h1 != h3

    # A DeterministicSingleTimeSeries shares the underlying SingleTimeSeries array,
    # so it reports the same hash. transform_single_time_series! is system-wide, so
    # every component's STS gains a DST over its own (shared) array.
    IS.transform_single_time_series!(
        sys, IS.DeterministicSingleTimeSeries, Dates.Hour(6), Dates.Hour(6))
    dst_key = only(
        IS.list_time_series_metadata(
            c1;
            time_series_type = IS.DeterministicSingleTimeSeries,
        ))
    @test IS.get_time_series_hash(c1, dst_key) == h1

    # System-wide grouping, default: only the arrays referenced more than once.
    # Array A is shared by c1 and c2; array B is c3's alone and so is excluded.
    # The derived DeterministicSingleTimeSeries are excluded everywhere.
    groups = IS.get_time_series_array_groups(sys)
    @test keytype(groups) === String
    @test Set(keys(groups)) == Set([h1])
    @test Set(IS.get_name(o) for (o, _) in groups[h1]) == Set(["c1", "c2"])
    @test length(groups[h1]) == 2
    for (o, k) in groups[h1]
        @test k isa IS.TimeSeriesKey{<:IS.SingleTimeSeries}
        @test IS.get_time_series_type(k) <: IS.SingleTimeSeries
        @test IS.get_time_series_hash(o, k) == h1
    end

    # only_shared = false adds the arrays with a single reference.
    # A key has no name of its own; its association id identifies it.
    ids(pairs) = Set(
        (IS.get_name(o), IS.get_association_id(k), IS.get_time_series_type(k))
        for (o, k) in pairs
    )
    all_groups = IS.get_time_series_array_groups(sys; only_shared = false)
    @test Set(keys(all_groups)) == Set([h1, h3])
    @test ids(all_groups[h1]) == ids(groups[h1])
    @test Set(IS.get_name(o) for (o, _) in all_groups[h3]) == Set(["c3"])
    @test length(all_groups[h3]) == 1
    @test all(
        !(IS.get_time_series_type(k) <: IS.DeterministicSingleTimeSeries)
        for pairs in values(all_groups) for (_, k) in pairs
    )

    # A key with no matching stored array (an owner that has none) raises the public
    # ArgumentError, not the store's NotFoundError.
    c4 = IS.TestComponent("c4", 5)
    IS.add_component!(sys, c4)
    @test_throws ArgumentError IS.get_time_series_hash(c4, k1)
end

@testset "Test bulk time series content hashes" begin
    sys = IS.SystemData()
    c1 = IS.TestComponent("c1", 5)
    c2 = IS.TestComponent("c2", 5)
    c3 = IS.TestComponent("c3", 5)
    c4 = IS.TestComponent("c4", 5)
    foreach(c -> IS.add_component!(sys, c), (c1, c2, c3, c4))
    id(c) = IS.get_id(c)

    initial_time = Dates.DateTime("2020-01-01")
    resolution = Dates.Hour(1)
    shared = ones(48)
    mk(vals; name = "load") = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(initial_time; length = length(vals), step = resolution), vals),
        name = name)

    k1 = IS.add_time_series!(sys, c1, mk(copy(shared)))
    IS.add_time_series!(sys, c2, mk(copy(shared)))      # identical -> deduped
    IS.add_time_series!(sys, c3, mk(collect(1.0:48.0))) # distinct array
    # c4 stores nothing named "load".

    # One catalog query resolves the whole collection; owners with no matching
    # series are absent, and every returned hash agrees with the per-owner call.
    hashes = IS.get_time_series_hashes((c1, c2, c3, c4), IS.SingleTimeSeries, "load")
    @test typeof(hashes) === Dict{Int, String}
    @test Set(keys(hashes)) == Set((id(c1), id(c2), id(c3)))
    @test hashes[id(c1)] == IS.get_time_series_hash(c1, k1)
    @test hashes[id(c1)] == hashes[id(c2)]
    @test hashes[id(c1)] != hashes[id(c3)]
    @test all(h -> length(h) == 64, values(hashes))

    # Empty collection, unmatched name, unmatched resolution, or an unmatched
    # type each yield an empty result rather than erroring.
    @test isempty(
        IS.get_time_series_hashes(IS.TestComponent[], IS.SingleTimeSeries, "load"),
    )
    @test isempty(IS.get_time_series_hashes((c1, c2), IS.SingleTimeSeries, "nope"))
    @test isempty(
        IS.get_time_series_hashes(
            (c1, c2), IS.SingleTimeSeries, "load"; resolution = Dates.Minute(5),
        ),
    )
    @test isempty(IS.get_time_series_hashes((c1, c2), IS.Deterministic, "load"))
    # A matching resolution filter narrows without losing anyone.
    @test IS.get_time_series_hashes(
        (c1, c2), IS.SingleTimeSeries, "load"; resolution = resolution,
    ) == Dict(id(c1) => hashes[id(c1)], id(c2) => hashes[id(c2)])

    # Owners outside any system have no store to consult; that is a caller mistake, not
    # an empty answer.
    loose = IS.TestComponent("loose", 5)
    @test_throws ArgumentError IS.get_time_series_hashes(
        [loose],
        IS.SingleTimeSeries,
        "load",
    )

    # A Deterministic query matches derived DSTs, which resolve to the
    # underlying SingleTimeSeries array; the STS query is unaffected by the
    # added DST rows.
    IS.transform_single_time_series!(
        sys, IS.DeterministicSingleTimeSeries, Dates.Hour(6), Dates.Hour(6))
    @test IS.get_time_series_hashes((c1, c3), IS.Deterministic, "load") ==
          Dict(id(c1) => hashes[id(c1)], id(c3) => hashes[id(c3)])
    @test IS.get_time_series_hashes((c1,), IS.SingleTimeSeries, "load") ==
          Dict(id(c1) => hashes[id(c1)])

    # Same owner/name/type twice with distinct arrays, distinguished only by
    # features: the unfiltered query is underdetermined and raises; a features
    # filter resolves it.
    wk = IS.add_time_series!(sys, c4, mk(collect(2.0:2.0:96.0); name = "wind");
        features = Dict("scenario" => "high"))
    IS.add_time_series!(sys, c4, mk(collect(3.0:3.0:144.0); name = "wind");
        features = Dict("scenario" => "low"))
    @test_throws ArgumentError IS.get_time_series_hashes(
        [c4], IS.SingleTimeSeries, "wind",
    )
    @test IS.get_time_series_hashes(
        [c4], IS.SingleTimeSeries, "wind"; features = Dict("scenario" => "high"),
    ) == Dict(id(c4) => IS.get_time_series_hash(c4, wk))
    # Multiple matches that resolve to the SAME array are not ambiguous.
    IS.add_time_series!(sys, c1, mk(copy(shared)); features = Dict("scenario" => "alt"))
    @test IS.get_time_series_hashes((c1,), IS.SingleTimeSeries, "load") ==
          Dict(id(c1) => hashes[id(c1)])

    # Native forecasts (their own system: forecast window parameters must stay
    # internally consistent, and the DST transform above uses different ones).
    sys2 = IS.SystemData()
    d1 = IS.TestComponent("d1", 5)
    d2 = IS.TestComponent("d2", 5)
    d3 = IS.TestComponent("d3", 5)
    foreach(c -> IS.add_component!(sys2, c), (d1, d2, d3))
    t0 = initial_time
    window(base) = SortedDict(
        t0 => [base, base + 1.0], t0 + resolution => [base + 10.0, base + 11.0])
    fk1 = IS.add_time_series!(sys2, d1,
        IS.Deterministic(; data = window(10.0), name = "fc", resolution = resolution))
    IS.add_time_series!(sys2, d2,
        IS.Deterministic(; data = window(50.0), name = "fc", resolution = resolution))

    fh = IS.get_time_series_hashes((d1, d2, d3), IS.Deterministic, "fc")
    @test Set(keys(fh)) == Set((id(d1), id(d2)))
    @test fh[id(d1)] == IS.get_time_series_hash(d1, fk1)
    @test fh[id(d1)] != fh[id(d2)]
    # The interval filter narrows the same way resolution does.
    @test IS.get_time_series_hashes(
        (d1, d2), IS.Deterministic, "fc"; interval = resolution,
    ) == fh
    @test isempty(
        IS.get_time_series_hashes(
            (d1, d2), IS.Deterministic, "fc"; interval = Dates.Hour(2),
        ),
    )
end

# Every reader test starts from a system of components named c1..cn on one grid.
const READER_T0 = Dates.DateTime("2020-01-01")
const READER_RES = Dates.Hour(1)

function _create_reader_system(n)
    sys = IS.SystemData()
    comps = [IS.TestComponent("c$i", 5) for i in 1:n]
    foreach(c -> IS.add_component!(sys, c), comps)
    return sys, comps
end

@testset "Test reader entry lookup by owner" begin
    sys, comps = _create_reader_system(3)
    t0, res = READER_T0, READER_RES
    for (i, c) in enumerate(comps[1:2])
        IS.add_time_series!(sys, c,
            IS.Deterministic(;
                data = SortedDict(t0 => [Float64(i), 0.0], t0 + res => [0.0, 0.0]),
                name = "load", resolution = res))
        IS.add_time_series!(sys, c,
            IS.SingleTimeSeries(;
                data = TimeSeries.TimeArray(
                    range(t0; length = 3, step = res), fill(Float64(i), 3)),
                name = "load"))
    end
    # Two forecasts of one owner that differ only in features.
    for zone in ("a", "b")
        IS.add_time_series!(sys, comps[2],
            IS.Deterministic(;
                data = SortedDict(t0 => [1.0, 2.0], t0 + res => [3.0, 4.0]),
                name = "zonal", resolution = res); features = Dict("zone" => zone))
    end

    reader =
        IS.build_forecast_reader(sys, IS.Deterministic; resolution = res, name = "load")
    IS.read_forecast_window!(reader, t0)
    for (i, c) in enumerate(comps[1:2])
        index = IS.get_forecast_entry_index(reader, c)
        @test IS.get_forecast_reader_entries(reader)[index].owner === c
        @test IS.get_forecast_window(reader, index) == [Float64(i), 0.0]
    end
    @test_throws ArgumentError IS.get_forecast_entry_index(reader, comps[3])
    # A repeated read is a no-op; a read at another timestamp still moves the reader.
    first_index = IS.get_forecast_entry_index(reader, comps[1])
    IS.read_forecast_window!(reader, t0)
    @test IS.get_forecast_window(reader, first_index) == [1.0, 0.0]
    IS.read_forecast_window!(reader, t0 + res)
    @test IS.get_forecast_window(reader, first_index) == [0.0, 0.0]
    IS.read_forecast_window!(reader, t0)
    @test IS.get_forecast_window(reader, first_index) == [1.0, 0.0]

    zonal =
        IS.build_forecast_reader(sys, IS.Deterministic; resolution = res, name = "zonal")
    @test_throws ArgumentError IS.get_forecast_entry_index(zonal, comps[2])

    static = IS.build_static_time_series_reader(sys; resolution = res, name = "load")
    IS.read_static_time_series_values!(static, t0)
    for (i, c) in enumerate(comps[1:2])
        index = IS.get_static_time_series_entry_index(static, c)
        @test IS.get_static_time_series_value(static, index) == Float64(i)
    end
    @test_throws ArgumentError IS.get_static_time_series_entry_index(static, comps[3])
end

@testset "Test ForecastReader with shared forecasts" begin
    sys, comps = _create_reader_system(4)
    t0, res = READER_T0, READER_RES
    # Two windows (interval 1h), horizon 2. c1-c3 add identical data (deduped to one
    # array); c4 is distinct.
    shared = SortedDict(t0 => [10.0, 11.0], t0 + res => [20.0, 21.0])
    other = SortedDict(t0 => [110.0, 111.0], t0 + res => [120.0, 121.0])
    for i in 1:3
        IS.add_time_series!(sys, comps[i],
            IS.Deterministic(; data = deepcopy(shared), name = "load", resolution = res))
    end
    IS.add_time_series!(sys, comps[4],
        IS.Deterministic(; data = deepcopy(other), name = "load", resolution = res))

    reader = IS.build_forecast_reader(sys, IS.Deterministic; resolution = res)

    tl = IS.get_forecast_reader_timeline(reader)
    @test tl.initial_timestamp == t0
    @test tl.interval == Dates.Millisecond(res)
    @test tl.count == 2

    entries = IS.get_forecast_reader_entries(reader)
    # Four components, two unique arrays: four entries, two physical reads.
    @test length(entries) == 4
    @test length(reader) == 4
    @test IS.get_num_forecast_slots(reader) == 2
    # Entries are bound to their owner objects.
    @test Set(IS.get_name(e.owner) for e in entries) == Set(["c1", "c2", "c3", "c4"])
    @test all(e.key isa IS.TimeSeriesKey{<:IS.Forecast} for e in entries)

    # Reading window values requires a prior read.
    @test_throws ArgumentError IS.get_forecast_window(reader, 1)

    # c1-c3 share one slot; c4 is its own.
    by_name = Dict(IS.get_name(e.owner) => i for (i, e) in enumerate(entries))
    s1, s2, s3, s4 = (entries[by_name["c$i"]].slot for i in 1:4)
    @test s1 == s2 == s3
    @test s4 != s1

    # Window 0 (t0): shared components agree; c4 differs.
    IS.read_forecast_window!(reader, t0)
    @test IS.get_forecast_window(reader, by_name["c1"]) == [10.0, 11.0]
    @test IS.get_forecast_window(reader, by_name["c1"]) ==
          IS.get_forecast_window(reader, by_name["c2"]) ==
          IS.get_forecast_window(reader, by_name["c3"])
    @test IS.get_forecast_window(reader, by_name["c4"]) == [110.0, 111.0]

    # Window 1 (t0 + interval): buffers refilled in place.
    IS.read_forecast_window!(reader, t0 + res)
    @test IS.get_forecast_window(reader, by_name["c1"]) == [20.0, 21.0]
    @test IS.get_forecast_window(reader, by_name["c4"]) == [120.0, 121.0]

    # Off-timeline timestamps are a hard error.
    @test_throws Exception IS.read_forecast_window!(reader, t0 + Dates.Minute(30))

    # Each reader window equals the corresponding get_time_series window (oracle).
    for (i, e) in enumerate(entries)
        IS.read_forecast_window!(reader, t0)
        full = IS.get_time_series(IS.Deterministic, e.owner, "load")
        @test IS.get_forecast_window(reader, i) ==
              TimeSeries.values(IS.get_window(full, t0))
    end
end

@testset "Test ForecastReader includes DeterministicSingleTimeSeries sharing" begin
    sys, comps = _create_reader_system(3)
    t0, res = READER_T0, READER_RES
    sts_vals = collect(1.0:12.0)
    mk(vals) = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(t0; length = length(vals), step = res), vals),
        name = "load")
    # c1, c2 share identical SingleTimeSeries data; c3 is distinct.
    IS.add_time_series!(sys, comps[1], mk(copy(sts_vals)))
    IS.add_time_series!(sys, comps[2], mk(copy(sts_vals)))
    IS.add_time_series!(sys, comps[3], mk(collect(101.0:112.0)))
    # Derive a DeterministicSingleTimeSeries view over each shared array.
    IS.transform_single_time_series!(
        sys, IS.DeterministicSingleTimeSeries, Dates.Hour(3), Dates.Hour(3))

    reader = IS.build_forecast_reader(sys, IS.Deterministic; resolution = res)
    entries = IS.get_forecast_reader_entries(reader)
    # Three DST entries (one per component), but c1/c2 share the underlying array,
    # so only two physical slots.
    @test length(entries) == 3
    @test all(
        IS.get_time_series_type(e.key) <: IS.DeterministicSingleTimeSeries
        for e in entries
    )
    @test IS.get_num_forecast_slots(reader) == 2

    by_name = Dict(IS.get_name(e.owner) => i for (i, e) in enumerate(entries))
    @test entries[by_name["c1"]].slot == entries[by_name["c2"]].slot
    @test entries[by_name["c3"]].slot != entries[by_name["c1"]].slot

    IS.read_forecast_window!(reader, t0)
    # Window 0 of a DST(horizon 3) over 1:12 is [1, 2, 3]; the shared pair matches.
    @test IS.get_forecast_window(reader, by_name["c1"]) == [1.0, 2.0, 3.0]
    @test IS.get_forecast_window(reader, by_name["c1"]) ==
          IS.get_forecast_window(reader, by_name["c2"])
    @test IS.get_forecast_window(reader, by_name["c3"]) == [101.0, 102.0, 103.0]
end

@testset "Test ForecastReader Probabilistic window orientation" begin
    sys, comps = _create_reader_system(1)
    c = only(comps)
    t0, res = READER_T0, READER_RES
    horizon, percentiles = 2, [0.1, 0.5, 0.9]
    # Per-window matrices are (horizon, percentile).
    w0 = Float64[h * 10 + p for h in 1:horizon, p in 1:length(percentiles)]
    data = SortedDict(t0 => w0, t0 + res => w0 .+ 100)
    IS.add_time_series!(sys, c, IS.Probabilistic("load", data, percentiles, res))

    reader = IS.build_forecast_reader(sys, IS.Probabilistic; resolution = res)
    @test length(IS.get_forecast_reader_entries(reader)) == 1

    IS.read_forecast_window!(reader, t0)
    window = IS.get_forecast_window(reader, 1)
    # Oriented (horizon, percentile), matching get_window.
    @test size(window) == (horizon, length(percentiles))
    @test window == w0
    full = IS.get_time_series(IS.Probabilistic, c, "load")
    @test window == TimeSeries.values(IS.get_window(full, t0))
    # The orientation is free, so the window is a plain matrix over the read's values.
    @test window isa Matrix{Float64}
    IS.read_forecast_window!(reader, t0 + res)
    @test IS.get_forecast_window(reader, 1) == w0 .+ 100

    scenario_sys, (sc,) = _create_reader_system(1)
    scenarios = SortedDict(t0 => w0, t0 + res => w0 .+ 100)
    IS.add_time_series!(scenario_sys, sc, IS.Scenarios("load", scenarios, res))
    scenario_reader = IS.build_forecast_reader(scenario_sys, IS.Scenarios; resolution = res)
    IS.read_forecast_window!(scenario_reader, t0 + res)
    scenario_window = IS.get_forecast_window(scenario_reader, 1)
    @test scenario_window isa Matrix{Float64}
    @test scenario_window == w0 .+ 100
end

@testset "Test ForecastReader group accessors" begin
    sys, comps = _create_reader_system(3)
    t0, res = READER_T0, READER_RES
    # Two element types, so two groups: three scalar forecasts (c1 and c2 sharing
    # one array) and one of curves.
    expected = Dict{IS.TimeSeriesKey, Any}()
    val_keys = IS.TimeSeriesKey[]
    for (i, c) in enumerate(comps)
        base = i == 3 ? 100.0 : 0.0
        data =
            SortedDict(t0 => [base + 1.0, base + 2.0], t0 + res => [base + 3.0, base + 4.0])
        key = IS.add_time_series!(sys, c,
            IS.Deterministic(; data = data, name = "val", resolution = res))
        expected[key] = data
        push!(val_keys, key)
    end
    fds = SortedDict(
        t0 => [IS.LinearFunctionData(1.0, 0.0), IS.LinearFunctionData(2.0, 0.0)],
        t0 + res => [IS.LinearFunctionData(3.0, 0.0), IS.LinearFunctionData(4.0, 0.0)],
    )
    key = IS.add_time_series!(sys, comps[1],
        IS.Deterministic(; data = fds, name = "cost", resolution = res))
    expected[key] = fds

    reader = IS.build_forecast_reader(sys, IS.Deterministic; resolution = res)
    ngroups = IS.get_num_forecast_groups(reader)
    @test ngroups == 2
    @test IS.get_num_forecast_slots(reader) == 3

    entries = IS.get_forecast_reader_entries(reader)
    grouped = [IS.get_forecast_group_entries(reader, g) for g in 1:ngroups]
    # The group views partition the reader's entries.
    @test sum(length, grouped) == length(reader)
    @test Set(e.key for g in grouped for e in g) == Set(e.key for e in entries)

    # Reading a group before any read is an error, as it is per entry.
    @test_throws ArgumentError IS.get_forecast_group_windows(reader, 1)

    by_key = Dict(e.key => i for (i, e) in enumerate(entries))
    for t in (t0, t0 + res)
        IS.read_forecast_window!(reader, t)
        for g in 1:ngroups
            windows = IS.get_forecast_group_windows(reader, g)
            # One concrete window type per group: what makes the barrier pay.
            @test isconcretetype(eltype(windows))
            ents = grouped[g]
            @test length(windows) == length(ents)
            for (i, e) in enumerate(ents)
                @test e.group == g
                @test e.position == i
                @test windows[i] == expected[e.key][t]
                # ... and the group path agrees with the per-entry one.
                @test windows[i] === IS.get_forecast_window(reader, by_key[e.key])
            end
        end
    end
    # Entries sharing a slot (c1 and c2) share one decoded array.
    i1, i2 = by_key[val_keys[1]], by_key[val_keys[2]]
    @test entries[i1].slot == entries[i2].slot
    @test IS.get_forecast_window(reader, i1) === IS.get_forecast_window(reader, i2)
end

@testset "Test ForecastReader decodes a composite group in one call" begin
    sys, comps = _create_reader_system(3)
    t0, res = READER_T0, READER_RES
    step(n, v) = IS.PiecewiseStepData(collect(0.0:n), fill(v, n))
    # "even" has one width across its windows, so they decode stacked; "ragged" mixes
    # widths, so it falls back to one decode per window.
    for (name, segments) in (("even", (2, 2, 2)), ("ragged", (2, 3, 2)))
        expected = Dict{IS.TimeSeriesKey, Any}()
        for (i, c) in enumerate(comps)
            data = SortedDict(
                t0 => [step(segments[i], 10i + 1.0), step(segments[i], 10i + 2.0)],
                t0 + res =>
                    [step(segments[i], 10i + 3.0), step(segments[i], 10i + 4.0)],
            )
            key = IS.add_time_series!(sys, c,
                IS.Deterministic(; data = data, name = name, resolution = res))
            expected[key] = data
        end
        reader = IS.build_forecast_reader(sys, IS.Deterministic; resolution = res,
            name = name)
        for t in (t0, t0 + res)
            IS.read_forecast_window!(reader, t)
            for g in 1:IS.get_num_forecast_groups(reader)
                windows = IS.get_forecast_group_windows(reader, g)
                @test isconcretetype(eltype(windows))
                for (w, e) in zip(windows, IS.get_forecast_group_entries(reader, g))
                    @test w == expected[e.key][t]
                end
            end
        end
    end
end

@testset "Test StaticTimeSeriesReader" begin
    sys, comps = _create_reader_system(3)
    t0, res = READER_T0, READER_RES
    len = 24
    timestamps = range(t0; length = len, step = res)
    arrays = [collect(1.0:len) .* i for i in 1:3]
    for (c, vals) in zip(comps, arrays)
        IS.add_time_series!(sys, c,
            IS.SingleTimeSeries(;
                data = TimeSeries.TimeArray(timestamps, vals), name = "load"))
    end
    # A series at another resolution must not match the reader's filter.
    IS.add_time_series!(sys, comps[1],
        IS.SingleTimeSeries(;
            data = TimeSeries.TimeArray(
                range(t0; length = len, step = Dates.Minute(5)), rand(len)),
            name = "load_5min"))

    reader = IS.build_static_time_series_reader(sys; resolution = res)
    @test typeof(reader) === IS.StaticTimeSeriesReader
    @test length(reader) == 3

    grid = IS.get_static_time_series_reader_grid(reader)
    @test grid.initial_timestamp == t0
    @test grid.resolution == Dates.Millisecond(res)
    @test grid.length == len

    entries = IS.get_static_time_series_reader_entries(reader)
    @test Set(IS.get_name(e.owner) for e in entries) == Set(["c1", "c2", "c3"])
    @test all(e.key isa IS.TimeSeriesKey{<:IS.SingleTimeSeries} for e in entries)
    # All three scalar series pack into one columnar group: one read per step.
    @test IS.get_num_static_time_series_groups(reader) == 1

    # Reading values requires a prior read.
    @test_throws ArgumentError IS.get_static_time_series_value(reader, 1)

    by_name = Dict(IS.get_name(e.owner) => i for (i, e) in enumerate(entries))
    for (k, timestamp) in enumerate(timestamps)
        IS.read_static_time_series_values!(reader, timestamp)
        for i in 1:3
            @test IS.get_static_time_series_value(reader, by_name["c$i"]) ==
                  arrays[i][k]
        end
    end

    # Off-grid timestamps are a hard error.
    @test_throws Exception IS.read_static_time_series_values!(
        reader, t0 + Dates.Minute(30))

    # The name filter narrows the match.
    named = IS.build_static_time_series_reader(
        sys; resolution = Dates.Minute(5), name = "load_5min")
    @test length(named) == 1
end

@testset "Test StaticTimeSeriesReader with FunctionData elements" begin
    sys, comps = _create_reader_system(1)
    c = only(comps)
    t0, res = READER_T0, READER_RES
    len = 4
    fds = [IS.LinearFunctionData(1.0 * i, 2.0 * i) for i in 1:len]
    IS.add_time_series!(sys, c, IS.SingleTimeSeries("cost", t0, res, fds))

    reader = IS.build_static_time_series_reader(sys; resolution = res)
    @test length(reader) == 1
    for k in 1:len
        IS.read_static_time_series_values!(reader, t0 + res * (k - 1))
        @test IS.get_static_time_series_value(reader, 1) == fds[k]
    end
end

@testset "Test StaticTimeSeriesReader group accessors" begin
    sys, comps = _create_reader_system(3)
    t0, res = READER_T0, READER_RES
    len = 4
    # Two element types, so two groups: three scalar series and one of curves.
    expected = Dict{IS.TimeSeriesKey, Vector}()
    for (i, c) in enumerate(comps)
        v = [10.0 * i + j for j in 1:len]
        expected[IS.add_time_series!(sys, c, IS.SingleTimeSeries("val", t0, res, v))] = v
    end
    fds = [IS.LinearFunctionData(1.0 * j, 2.0 * j) for j in 1:len]
    expected[IS.add_time_series!(
        sys,
        comps[1],
        IS.SingleTimeSeries("cost", t0, res, fds),
    )] = fds

    reader = IS.build_static_time_series_reader(sys; resolution = res)
    ngroups = IS.get_num_static_time_series_groups(reader)
    @test ngroups == 2

    entries = IS.get_static_time_series_reader_entries(reader)
    grouped = [IS.get_static_time_series_group_entries(reader, g) for g in 1:ngroups]
    # The group views partition the reader's entries.
    @test sum(length, grouped) == length(reader)
    @test Set(e.key for g in grouped for e in g) == Set(e.key for e in entries)

    by_key = Dict(e.key => i for (i, e) in enumerate(entries))
    for k in 1:len
        IS.read_static_time_series_values!(reader, t0 + res * (k - 1))
        for g in 1:ngroups
            vals = IS.get_static_time_series_group_values(reader, g)
            ents = grouped[g]
            # The pairing the accessors promise: value i belongs to entry i.
            @test length(vals) == length(ents)
            for (i, e) in enumerate(ents)
                @test e.group == g
                @test e.column == i
                @test vals[i] == expected[e.key][k]
                # ... and the group path agrees with the per-entry one.
                @test vals[i] == IS.get_static_time_series_value(reader, by_key[e.key])
            end
        end
    end

    # Reading a group before any read is an error, as it is per entry.
    fresh = IS.build_static_time_series_reader(sys; resolution = res)
    @test_throws ArgumentError IS.get_static_time_series_group_values(fresh, 1)
    # The entry grouping is fixed at build and needs no read.
    @test length(IS.get_static_time_series_group_entries(fresh, 1)) > 0
end

@testset "Test StaticTimeSeriesReader decodes each element type in its own group" begin
    sys, comps = _create_reader_system(2)
    t0, res = READER_T0, READER_RES
    len = 4
    # A LinearFunctionData and an NTuple{2, Float64} are each two Float64 slots,
    # so they agree on dtype and element_shape and are told apart only by their
    # element_type. The store groups on that too, so these land in two groups —
    # each decoded whole, under its own tag, into its own cache slot.
    fds = [IS.LinearFunctionData(1.0 * i, 2.0 * i) for i in 1:len]
    tups = [(10.0 * i, 20.0 * i) for i in 1:len]
    fd_key = IS.add_time_series!(sys, comps[1], IS.SingleTimeSeries("v", t0, res, fds))
    tup_key = IS.add_time_series!(sys, comps[2], IS.SingleTimeSeries("v", t0, res, tups))

    reader = IS.build_static_time_series_reader(sys; resolution = res)
    entries = IS.get_static_time_series_reader_entries(reader)
    by_key = Dict(e.key => i for (i, e) in enumerate(entries))
    fd_i, tup_i = by_key[fd_key], by_key[tup_key]
    @test IS.get_num_static_time_series_groups(reader) == 2
    for k in 1:len
        IS.read_static_time_series_values!(reader, t0 + res * (k - 1))
        @test IS.get_static_time_series_value(reader, fd_i) == fds[k]
        @test IS.get_static_time_series_value(reader, tup_i) == tups[k]
    end
end

@testset "Test StaticTimeSeriesReader with multidimensional scalar series" begin
    sys, comps = _create_reader_system(1)
    c = only(comps)
    t0, res = READER_T0, READER_RES
    len = 4
    # A rank-2 scalar series holds a vector per step; a rank-3 one holds a matrix.
    # Neither is a composite element type, so the slice is the value — there is
    # nothing to decode, and nothing to collapse to a single element.
    mat = reshape(collect(1.0:(len * 3)), len, 3)
    cube = reshape(collect(1.0:(len * 3 * 2)), len, 3, 2)
    mat_key = IS.add_time_series!(sys, c, IS.SingleTimeSeries("matrix", t0, res, mat))
    cube_key = IS.add_time_series!(sys, c, IS.SingleTimeSeries("cube", t0, res, cube))

    reader = IS.build_static_time_series_reader(sys; resolution = res)
    entries = IS.get_static_time_series_reader_entries(reader)
    by_key = Dict(e.key => i for (i, e) in enumerate(entries))
    by_name = Dict("matrix" => by_key[mat_key], "cube" => by_key[cube_key])
    for k in 1:len
        IS.read_static_time_series_values!(reader, t0 + res * (k - 1))
        @test IS.get_static_time_series_value(reader, by_name["matrix"]) == mat[k, :]
        @test IS.get_static_time_series_value(reader, by_name["cube"]) == cube[k, :, :]
    end
end

@testset "Test time series context rollback" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    make_ts(name, base) = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(initial_time; length = 8, step = resolution),
            collect(base:(base + 7.0)),
        ),
        name = name,
    )

    IS.add_time_series!(sys, component, make_ts("keep", 0.0))

    # A throwing block undoes everything it did -- adds and removals alike.
    # Outside a block the removal would be irreversible: the store frees the
    # array as soon as its last reference goes.
    @test_throws ErrorException IS.time_series_transaction(sys) do txn
        IS.add_time_series!(txn, component, make_ts("added", 100.0))
        IS.remove_time_series!(sys, IS.SingleTimeSeries, component, "keep")
        error("boom")
    end
    keys = IS.list_time_series_metadata(component)
    @test length(keys) == 1
    @test IS.get_name(keys[1]) == "keep"
    # The data came back, not just the catalog row.
    restored = IS.get_time_series(IS.SingleTimeSeries, component, "keep")
    @test TimeSeries.values(IS.get_data(restored))[1] == 0.0

    # A clean block commits.
    IS.time_series_transaction(sys) do txn
        IS.add_time_series!(txn, component, make_ts("added", 100.0))
    end
    @test length(IS.list_time_series_metadata(component)) == 2
end

@testset "Test failed commit rolls back the store transaction" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    make_ts(name) = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(initial_time; length = 8, step = resolution), collect(1.0:8.0),
        ),
        name = name,
    )
    store = sys.time_series_manager.data_store.inner

    IS.add_time_series!(sys, component, make_ts("dup"))

    # A staged duplicate is rejected only at the final flush, which runs inside
    # `commit!` after the block has already returned. The failure must roll the
    # store transaction back and release the write lock, not leak it open.
    @test_throws ArgumentError IS.time_series_transaction(sys) do txn
        IS.add_time_series!(txn, component, make_ts("dup"))
    end
    @test !IS.InfraStore.in_transaction(store)

    # The store is not wedged: a subsequent block commits at the top level, not
    # nested inside a leaked transaction.
    IS.time_series_transaction(sys) do txn
        IS.add_time_series!(txn, component, make_ts("after"))
    end
    @test !IS.InfraStore.in_transaction(store)
    names = Set(IS.get_name(k) for k in IS.list_time_series_metadata(component))
    @test names == Set(["dup", "after"])
end

@testset "Test adding to a bare store by owner id" begin
    # The store-writing seam: no SystemData, no component — the owner is an id and a
    # type name, as an importer staging a document's sidecar has.
    store = IS.Store(; in_memory = true)
    try
        category = IS.get_owner_category(IS.InfrastructureSystemsComponent)
        timestamps = range(Dates.DateTime(2024, 1, 1); length = 3, step = Dates.Hour(1))
        sts = IS.SingleTimeSeries(;
            name = "max_active_power",
            data = TimeSeries.TimeArray(timestamps, [0.5, 0.6, 0.7]),
        )
        key = IS.add_time_series!(store, 7, "PowerLoad", category, sts)
        @test key isa IS.TimeSeriesKey{IS.SingleTimeSeries{Float64}}

        row = only(IS.list_time_series_metadata(store))
        @test IS.get_association_id(row) == IS.get_association_id(key)
        @test IS.get_owner_id(row) == 7
        @test IS.get_name(row) == "max_active_power"
        @test IS.get_time_series_key(row) == key

        # No SystemData behind this store either, so the round trip goes through the
        # store-level read directly.
        @test IS.get_array(IS.get_time_series(store, key)) == IS.get_array(sts)
        sliced = IS.get_time_series(store, key; start_time = timestamps[2], len = 2)
        @test IS.get_array(sliced) == IS.get_array(sts)[2:3]

        # A composite element type survives the same path; the key types on it, which
        # is what a wire-format curve naming this association depends on.
        pw = IS.SingleTimeSeries(;
            name = "heat_rate",
            data = TimeSeries.TimeArray(
                timestamps,
                [IS.LinearFunctionData(8.0, 0.0), IS.LinearFunctionData(8.5, 0.0),
                    IS.LinearFunctionData(9.0, 0.0)],
            ),
        )
        pw_key = IS.add_time_series!(store, 1, "ThermalStandard", category, pw)
        @test pw_key isa IS.TimeSeriesKey{IS.SingleTimeSeries{IS.LinearFunctionData}}
        # The key the add hands back is the key the catalog resolves that id to,
        # element type included.
        @test IS.get_time_series_key(store, Int(IS.get_association_id(pw_key))) == pw_key

        # An irregular series goes through the same call.
        nts = IS.NonSequentialTimeSeries(;
            name = "irregular",
            data = TimeSeries.TimeArray(
                [Dates.DateTime(2024, 1, 1), Dates.DateTime(2024, 1, 1, 3)], [1.0, 2.0],
            ),
        )
        nts_key = IS.add_time_series!(store, 7, "PowerLoad", category, nts)
        @test nts_key isa IS.TimeSeriesKey{IS.NonSequentialTimeSeries{Float64}}
        @test length(IS.list_time_series_metadata(store)) == 3
        @test IS.get_array(IS.get_time_series(store, nts_key)) == IS.get_array(nts)

        # A forecast's window parameters are validated against the store itself, the
        # same as the manager path does against a TimeSeriesManager.
        forecast = IS.Deterministic(
            "fx",
            Dict(Dates.DateTime(2024, 1, 1) => collect(1.0:3.0)),
            Dates.Hour(1),
        )
        forecast_key = IS.add_time_series!(store, 7, "PowerLoad", category, forecast)
        @test forecast_key isa IS.TimeSeriesKey{IS.Deterministic{Float64}}
        @test IS.get_data(IS.get_time_series(store, forecast_key)) ==
              IS.get_data(forecast)
        @test IS.get_count(IS.get_time_series(store, forecast_key; count = 1)) == 1
        # `count` names forecast windows; it does not apply to a static key.
        @test_throws ArgumentError IS.get_time_series(store, key; count = 1)

        # The same data checks and feature normalization as the manager path.
        backwards = IS.NonSequentialTimeSeries(
            "backwards",
            [Dates.DateTime(2024, 1, 1, 3), Dates.DateTime(2024, 1, 1)],
            [1.0, 2.0],
        )
        @test_throws IS.ConflictingInputsError IS.add_time_series!(
            store, 7, "PowerLoad", category, backwards,
        )
        featured = IS.SingleTimeSeries(sts, "featured")
        IS.add_time_series!(store, 7, "PowerLoad", category, featured;
            features = Dict(:scenario => "high"))
        @test IS.get_features(
            only(IS.list_time_series_metadata(store; name = "featured")),
        ) ==
              Dict("scenario" => "high")

        # Inside a store transaction the add defers to the commit rather than flushing.
        IS.InfraStore.begin_transaction!(store.inner)
        IS.add_time_series!(
            store,
            7,
            "PowerLoad",
            category,
            IS.SingleTimeSeries(sts, "txn"),
        )
        @test IS.InfraStore.in_transaction(store.inner)
        IS.InfraStore.commit_transaction!(store.inner)
        @test length(IS.list_time_series_metadata(store; name = "txn")) == 1
    finally
        IS.close!(store)
    end
end

@testset "Test is_read_only(store)" begin
    mktempdir() do dir
        store = IS.Store(; in_memory = true)
        path = joinpath(dir, "ts")
        try
            @test !IS.is_read_only(store)
            IS.serialize(store, path)
        finally
            IS.close!(store)
        end
        for read_only in (false, true)
            opened = IS.open_infrastore_store(path; read_only = read_only)
            try
                @test IS.is_read_only(opened) == read_only
            finally
                IS.close!(opened)
            end
        end
    end
end

@testset "Test get_file_path(store)" begin
    mktempdir() do dir
        store = IS.Store(; in_memory = true)
        path = joinpath(dir, "sidecar")
        try
            IS.serialize(store, path)
        finally
            IS.close!(store)
        end
        reopened = IS.open_infrastore_store(path)
        try
            @test IS.get_file_path(reopened) == abspath(path)
        finally
            IS.close!(reopened)
        end
    end
end

@testset "Test add_time_series! (Forecast) by owner id" begin
    store = IS.Store(; in_memory = true)
    try
        category = IS.get_owner_category(IS.InfrastructureSystemsComponent)
        resolution = Dates.Hour(1)
        initial_time = Dates.DateTime("2024-01-01")
        horizon_count = 3

        # (a) Two windows round-trip with both windows.
        data = Dict(
            initial_time => collect(1.0:horizon_count),
            initial_time + resolution => collect(2.0:(horizon_count + 1)),
        )
        forecast = IS.Deterministic("fx", data, resolution)
        key = IS.add_time_series!(store, 7, "PowerLoad", category, forecast)
        @test IS.get_count(IS.get_time_series(store, key)) == 2
        @test IS.get_data(IS.get_time_series(store, key)) == IS.get_data(forecast)

        # (b) A different (resolution, interval) group is independent.
        other = IS.Deterministic(
            "fx_daily",
            Dict(initial_time => collect(1.0:horizon_count)),
            Dates.Day(1),
        )
        other_key = IS.add_time_series!(store, 7, "PowerLoad", category, other)
        @test IS.get_resolution(IS.get_time_series(store, other_key)) == Dates.Day(1)

        # (c) A horizon that disagrees with the group's existing forecast is rejected,
        # the same as the manager path rejects it.
        conflicting = IS.Deterministic(
            "fx_conflict",
            Dict(initial_time => collect(1.0:(horizon_count + 1))),
            resolution;
            interval = resolution,
        )
        @test_throws IS.ConflictingInputsError IS.add_time_series!(
            store, 7, "PowerLoad", category, conflicting,
        )

        # (d) Adding the same owner/name twice is a duplicate.
        @test_throws ArgumentError IS.add_time_series!(
            store, 7, "PowerLoad", category, forecast,
        )
    finally
        IS.close!(store)
    end
end

@testset "Test additions take their ids from the store" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    make_ts(name) = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(initial_time; length = 8, step = resolution), collect(1.0:8.0),
        ),
        name = name,
    )

    # An add through a transaction writes the row on the spot, so it hands back the
    # key just as a direct add does — there is nothing buffered to defer it.
    keys = IS.time_series_transaction(sys) do txn
        return [IS.add_time_series!(txn, component, make_ts("added_$i")) for i in 1:5]
    end
    @test length(keys) == 5
    @test all(k -> k isa IS.TimeSeriesKey{<:IS.SingleTimeSeries}, keys)

    # A key is its id; the names are on the rows those ids resolve to.
    stored = Dict(
        IS.get_association_id(md) => md for md in IS.list_time_series_metadata(component)
    )
    @test [IS.get_name(stored[IS.get_association_id(k)]) for k in keys] ==
          ["added_$i" for i in 1:5]
    for key in keys
        @test IS.get_time_series_key(stored[IS.get_association_id(key)]) == key
    end
end

@testset "Test a rolled-back block unwrites the rows its keys named" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    ts = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(Dates.DateTime("2020-09-01"); length = 8, step = Dates.Hour(1)),
            collect(1.0:8.0),
        ),
        name = "rolled",
    )

    key = nothing
    @test_throws ErrorException IS.time_series_transaction(sys) do txn
        key = IS.add_time_series!(txn, component, ts)
        # The row is written and its id minted; the rollback below unwrites both.
        @test IS.has_time_series(component, IS.SingleTimeSeries, "rolled")
        error("boom")
    end
    @test isempty(IS.list_time_series_metadata(component))
    @test_throws ArgumentError IS.get_time_series(component, key)
end

@testset "Test time series context nesting and reuse" begin
    sys = IS.SystemData()
    component = IS.TestComponent("Component1", 5)
    IS.add_component!(sys, component)
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    make_ts(name) = IS.SingleTimeSeries(;
        data = TimeSeries.TimeArray(
            range(initial_time; length = 8, step = resolution), collect(1.0:8.0),
        ),
        name = name,
    )

    # Blocks nest innermost-first: an inner failure undoes only its own work and
    # leaves the enclosing block usable.
    outer_txn = nothing
    IS.time_series_transaction(sys) do txn
        outer_txn = txn
        IS.add_time_series!(txn, component, make_ts("outer"))
        @test_throws ErrorException IS.time_series_transaction(sys) do inner
            IS.add_time_series!(inner, component, make_ts("inner"))
            error("inner failed")
        end
    end
    names = Set(IS.get_name(k) for k in IS.list_time_series_metadata(component))
    @test names == Set(["outer"])

    # A transaction is valid only inside its own block.
    @test_throws ArgumentError IS.add_time_series!(
        outer_txn, component, make_ts("late"),
    )

    # A transaction opened on one system rejects a component stored in another:
    # its owner check runs against the system that opened the block.
    other = IS.SystemData()
    other_component = IS.TestComponent("Other", 5)
    IS.add_component!(other, other_component)
    IS.time_series_transaction(sys) do txn
        @test_throws ArgumentError IS.add_time_series!(
            txn, other_component, make_ts("foreign"),
        )
    end
end
