@testset "outputs types: axis names and lengths" begin
    t0 = DateTime(2024, 1, 1)
    time_axis = IS.TimeAxis(t0, Dates.Hour(1), 3)
    execution = IS.ExecutionAxis(t0, Dates.Day(1), 2)
    horizon = IS.HorizonAxis(Dates.Minute(5), 12)
    one = IS.ComponentAxis([IS.ComponentAxisColumn("Compressor")], 4)
    pair = IS.ComponentAxis(
        [IS.ComponentAxisColumn("CompressorReserve"),
            IS.ComponentAxisColumn("Compressor")], 5)
    subset = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 6, "monitored")
    label = IS.LabelAxis("port", ["inlet", "outlet"])
    @test IS.axis_name.([time_axis, execution, horizon]) == ["time", "execution", "horizon"]
    @test IS.axis_name(IS.TimeAxis) == "time"
    @test IS.axis_name(IS.ExecutionAxis) == "execution"
    @test IS.axis_name(IS.HorizonAxis) == "horizon"
    @test IS.axis_name(one) == "Compressor"
    @test IS.axis_name(pair) == "CompressorReserve__Compressor"
    @test IS.axis_name(subset) == "Pipe__monitored"
    @test IS.axis_name(label) == "port"
    @test IS.axis_length.([time_axis, execution, horizon, one, pair, subset, label]) ==
          [3, 2, 12, 4, 5, 6, 2]
    @test time_axis.resolution == Dates.Millisecond(3_600_000)
end

@testset "outputs types: axis rules" begin
    t0 = DateTime(2024, 1, 1)
    time_axis = IS.TimeAxis(t0, Dates.Hour(1), 3)
    execution = IS.ExecutionAxis(t0, Dates.Day(1), 2)
    horizon = IS.HorizonAxis(Dates.Minute(5), 12)
    component = IS.ComponentAxis([IS.ComponentAxisColumn("Junction")], 2)
    label = IS.LabelAxis("port", ["inlet"])
    axes = IS.OutputAxis[time_axis, execution, horizon, component, label]
    @test IS.axis_timestamps(time_axis) == [t0, t0 + Dates.Hour(1), t0 + Dates.Hour(2)]
    @test IS.axis_timestamps(execution) == [t0, t0 + Dates.Day(1)]
    @test IS.is_append_axis.(axes) == [false, true, false, false, false]
    @test IS.shrinks_first.(axes) == [true, false, true, false, false]
    @test IS.takes_axis_data.(axes) == [false, false, false, true, false]
    @test IS.get_horizon(horizon) == Dates.Millisecond(3_600_000)
    @test_throws OverflowError IS.get_horizon(
        IS.HorizonAxis(Dates.Millisecond(typemax(Int64)), 2),
    )
    @test IS.axis_group("Plan", component) == "/Plan/axes/Junction"
end

@testset "outputs types: dataset, column, and document" begin
    dataset = IS.OutputDataset(
        "pipe_flow", "FlowVariable", Dict{String, String}(),
        Dict{String, IS.AnnotationValue}(), ["time", "Pipe"], "f64", "NaN",
        "VolumeFlow", IS.NU, "m3/s", [3, 2], ["shuffle"], "time",
    )
    @test IS.dataset_path("m", dataset) == "/m/datasets/pipe_flow"
    @test IS.get_axis_names(dataset) == ["time", "Pipe"]
    plain = IS.OutputColumn("execution", "i64")
    timed = IS.OutputColumn("solve_time", "f64", "Duration", IS.NU, "s")
    @test !IS.has_units(plain)
    @test IS.has_units(timed)
    @test IS.get_units(timed) == "s"
    @test IS.get_unit_system(timed) == IS.NU
    @test_throws ArgumentError IS.get_units(plain)
    table = IS.OutputTable("stats", 2, [plain, timed])
    @test IS.table_group("m", table) == "/m/tables/stats"
    producer = IS.ProducerInfo("Example", "0.1.0", "julia $VERSION")
    doc = IS.OutputsDocument("single", producer, Dict("u" => "system-1"), IS.OutputsModel[])
    @test doc.schema_version == IS.OUTPUTS_SCHEMA_VERSION
    @test doc.status == IS.Simulation.RunStatus.RUNNING
    @test typeof(doc.simulation) == IS.Simulation.NoSimulation
    params = IS.Simulation.SimulationParams(DateTime(2024, 1, 1), Dates.Day(1), 2, ["Plan"])
    with_sim = IS.OutputsDocument("simulation", producer, Dict("u" => "system-1"),
        IS.OutputsModel[], params)
    @test with_sim.simulation.num_steps == 2
end

@testset "outputs types: document, producer, model, dataset, and column accessors" begin
    column = IS.OutputColumn("execution", "i32")
    dataset = IS.OutputDataset(
        "pipe_flow", "FlowVariable", Dict{String, String}(),
        Dict{String, IS.AnnotationValue}(), ["time"], "f32", "NaN",
        "VolumeFlow", IS.NU, "m3/s", [3], ["shuffle", "deflate:5"], "time",
    )
    model = IS.OutputsModel(;
        name = "model", model_type = "emulation", source_data_uuid = "u",
        supports_realized_values_post_calculation = false,
        settings = Dict{String, Any}(), axes = IS.OutputAxis[], datasets = [dataset],
        tables = [IS.OutputTable("stats", 2, [column])],
    )
    utc = IS.TimeZones.TimeZone("UTC")
    doc = IS.OutputsDocument(
        "0.0.9", "single", IS.ProducerInfo("Example", "1.2.3", "julia 1.11.4"),
        IS.TimeZones.ZonedDateTime(2024, 1, 2, 3, utc), IS.Simulation.RunStatus.RUNNING,
        Dict("u" => "system-u"), IS.Simulation.NoSimulation(), [model],
    )
    @test IS.get_schema_version(doc) == "0.0.9"
    @test IS.get_kind(doc) == "single"
    @test IS.get_created_at(doc) == IS.TimeZones.ZonedDateTime(2024, 1, 2, 3, utc)
    producer = IS.get_producer(doc)
    @test IS.get_package(producer) == "Example"
    @test IS.get_version(producer) == "1.2.3"
    @test IS.get_runtime(producer) == "julia 1.11.4"
    @test IS.get_name.(IS.get_tables(model)) == ["stats"]
    @test IS.get_dtype(dataset) == "f32"
    @test IS.get_fill_value(dataset) == "NaN"
    @test IS.get_filters(dataset) == ["shuffle", "deflate:5"]
    @test IS.get_status_axis(dataset) == "time"
    @test IS.get_dtype(column) == "i32"
end

@testset "outputs types: attachments" begin
    a = IS.OutputAttachment(; name = "factors", format = "test_format", format_version = 1)
    @test IS.get_name(a) == "factors"
    @test IS.get_format(a) == "test_format"
    @test IS.get_format_version(a) == 1
    @test IS.attachment_path("m", "factors") == "/m/attachments/factors"
    m = IS.read_outputs_document(outputs_fixture("single"))
    model = outputs_model(m, "model")
    @test isempty(IS.get_attachments(model))
    @test !IS.has_attachment(model, "factors")
    with = _with(model; attachments = [a])
    @test IS.get_attachments(with) == [a]
    @test IS.has_attachment(with, "factors")
    @test IS.get_attachment(with, "factors") == a
    @test_throws ArgumentError IS.get_attachment(with, "nope")
    @test_throws "model model: no attachment nope" IS.get_attachment(with, "nope")
end

@testset "outputs shared helpers" begin
    expected = "system-00000000-0000-0000-0000-000000000001"
    @test IS.system_bundle_dirname(Base.UUID(UInt128(1))) == expected
    @test IS.system_bundle_dirname("00000000-0000-0000-0000-000000000001") == expected
end

@testset "outputs: resolve_ids_and_names names an entity type without a method" begin
    labels = ["l$i" for i in 1:12]
    err = try
        IS.resolve_ids_and_names(:sys, Float64, labels)
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("entity type Float64 has no id resolution", err.msg)
    @test occursin("system of type Symbol", err.msg)
    @test occursin("\"l1\", \"l2\"", err.msg)
    @test occursin("\"l10\"", err.msg)
    @test !occursin("\"l11\"", err.msg)
    @test occursin("and 2 more", err.msg)
    @test_throws r"labels: none$" IS.resolve_ids_and_names(:sys, Float64, String[])
end
