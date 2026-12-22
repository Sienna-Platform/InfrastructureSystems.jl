# Tests a time series manager of a System loaded without time series.

function _data_without_time_series()
    mgr = IS.TimeSeriesManager(; in_memory = true, loaded_without_time_series = true)
    data = IS.SystemData([], mgr, 1, Dict{String, Set{Int}}(),
        IS.SupplementalAttributeManager(IS.get_data_store(mgr)),
        IS.InfrastructureSystemsInternal())
    component = IS.TestComponent("component1", 5)
    IS.add_component!(data, component)
    return data, component
end

_hourly_series() = IS.SingleTimeSeries(
    "static",
    TimeSeries.TimeArray(
        [Dates.DateTime(2024, 1, 1) + Dates.Hour(i - 1) for i in 1:4], collect(1.0:4.0),
    ),
)

_without_message(series, owner) =
    "$series of $owner cannot be used: the System was loaded without time series (read_time_series_data = false). Load it with read_time_series_data = true to add, remove, or read time series."

@testset "time series without data: adds, removes, and reads refuse with one message" begin
    data, component = _data_without_time_series()
    @test IS.loaded_without_time_series(data.time_series_manager)
    @test !IS.loaded_without_time_series(IS.TimeSeriesManager(; in_memory = true))
    ts = _hourly_series()
    @test_throws ArgumentError(_without_message(summary(ts), summary(component))) IS.add_time_series!(
        data,
        component,
        ts,
    )
    key = IS.TimeSeriesKey{IS.SingleTimeSeries{Float64}}(7)
    @test_throws ArgumentError(_without_message(summary(key), summary(component))) IS.get_time_series(
        component,
        key,
    )
    by_name = "SingleTimeSeries time series \"static\""
    @test_throws ArgumentError(_without_message(by_name, summary(component))) IS.get_time_series(
        IS.SingleTimeSeries,
        component,
        "static",
    )
    @test_throws ArgumentError(_without_message(by_name, summary(component))) IS.remove_time_series!(
        data,
        IS.SingleTimeSeries,
        component,
        "static",
    )
    @test_throws ArgumentError(_without_message(summary(key), summary(component))) IS.remove_time_series!(
        data,
        component,
        key,
    )
    @test_throws ArgumentError(_without_message("time series", summary(component))) IS.clear_time_series!(
        component,
    )
    @test_throws ArgumentError(_without_message("time series", "this System")) IS.time_series_transaction(
        _ -> nothing,
        data,
    )
    @test_throws ArgumentError(_without_message("time series", "this System")) IS.remove_time_series!(
        data,
        IS.SingleTimeSeries,
    )
end

@testset "time series without data: caches refuse with the same message" begin
    _, component = _data_without_time_series()
    static = _without_message("SingleTimeSeries time series \"static\"", summary(component))
    forecast =
        _without_message("Deterministic time series \"forecast\"", summary(component))
    initial_time = Dates.DateTime(2024, 1, 1)
    @test_throws ArgumentError(static) IS.StaticTimeSeriesCache(
        IS.SingleTimeSeries,
        component,
        "static",
    )
    @test_throws ArgumentError(forecast) IS.ForecastCache(
        IS.Deterministic,
        component,
        "forecast",
    )
    @test_throws ArgumentError(static) IS.make_time_series_cache(
        IS.SingleTimeSeries,
        component,
        "static",
        initial_time,
        4,
    )
    @test_throws ArgumentError(forecast) IS.make_time_series_cache(
        IS.Deterministic,
        component,
        "forecast",
        initial_time,
        4,
    )
end

@testset "time series without data: queries answer as for an empty store" begin
    data, component = _data_without_time_series()
    @test_logs min_level = Logging.Error @test !IS.has_time_series(component)
    @test_logs min_level = Logging.Error @test isempty(
        IS.list_time_series_metadata(component),
    )
    @test_logs min_level = Logging.Error @test isempty(
        IS.openapi_time_series_association_rows(data),
    )
    @test_throws "No matching metadata is stored." IS.get_time_series_metadata(
        IS.SingleTimeSeries,
        component,
        "static",
    )
end

@testset "time series without data: a read-only manager keeps its own message" begin
    mgr = IS.TimeSeriesManager(; in_memory = true, read_only = true)
    @test !IS.loaded_without_time_series(mgr)
    @test_throws "Time series operation is not allowed in read-only mode." IS.clear_time_series!(
        mgr,
    )
end
