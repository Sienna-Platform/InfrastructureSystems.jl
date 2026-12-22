# Tests the status axis of datasets, the default filters, and the execution order rule.

const _STATUS_T0 = Dates.DateTime(2024, 1, 1)
_pipe_axis() = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 2)

function _flow_descriptor(name, axes; kwargs...)
    return IS.dataset_descriptor(
        name, "FlowVariable", IS.OutputAxis[axes...];
        quantity_kind = "VolumeFlow", unit_system = IS.NU, natural_units = "m3/s",
        kwargs...,
    )
end

@testset "outputs status axis: the descriptor fills status_axis and writes no filters" begin
    execution = IS.ExecutionAxis(_STATUS_T0, Dates.Hour(24), 2)
    horizon = IS.HorizonAxis(Dates.Hour(1), 24)
    time = IS.TimeAxis(_STATUS_T0, Dates.Hour(1), 3)
    d = _flow_descriptor("FlowVariable__Pipe", [execution, _pipe_axis(), horizon])
    @test IS.has_status_axis(d)
    @test IS.get_status_axis(d) == "execution"
    @test IS.get_filters(d) == String[]
    @test IS.get_status_axis(
        _flow_descriptor("FlowVariable__Pipe", [_pipe_axis(), time]),
    ) == "time"
    static = _flow_descriptor("FlowVariable__Pipe", [_pipe_axis()])
    @test !IS.has_status_axis(static)
    @test_throws "dataset FlowVariable__Pipe has no status axis" IS.get_status_axis(static)
end

@testset "outputs status axis: a dataset without filters is written and read back" begin
    dir = mktempdir()
    uuid = "11111111-2222-3333-4444-555555555555"
    time = IS.TimeAxis(_STATUS_T0, Dates.Hour(1), 3)
    plain = _flow_descriptor("FlowVariable__Pipe", [time, _pipe_axis()])
    packed = _flow_descriptor("PackedFlowVariable__Pipe", [time, _pipe_axis()];
        qualifiers = Dict("variant" => "packed"), filters = ["shuffle", "deflate:3"])
    model = IS.OutputsModel(; name = "model", model_type = "emulation",
        source_data_uuid = uuid, supports_realized_values_post_calculation = false,
        settings = Dict{String, Any}(), axes = IS.OutputAxis[time, _pipe_axis()],
        datasets = [plain, packed])
    doc = IS.OutputsDocument("single", IS.ProducerInfo("Test", "0.1.0", "julia $VERSION"),
        Dict(uuid => "system-1"), [model])
    w = IS.open_outputs_writer(dir, doc;
        axis_data = Dict(("model", "Pipe") => IS.AxisData(Int64[1 2], ["p1" "p2"])))
    values = [1.0 2.0 3.0; 4.0 5.0 6.0]
    IS.write_values!(w, "model", "FlowVariable__Pipe", values)
    IS.write_values!(w, "model", "PackedFlowVariable__Pipe", values)
    mkpath(joinpath(dir, "system-1"))
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        pipeline(name) = HDF5.Filters.FilterPipeline(
            HDF5.get_create_properties(f["/model/datasets/$name"]))
        @test length(pipeline("FlowVariable__Pipe")) == 0
        @test length(pipeline("PackedFlowVariable__Pipe")) == 2
    end
    reader = IS.open_outputs_reader(dir)
    @test IS.read_dataset(reader, "model", "FlowVariable__Pipe")[1] == values
    stored = IS._find_dataset(
        IS._find_model(IS.get_document(reader), "model"),
        "FlowVariable__Pipe",
    )
    @test IS.get_status_axis(stored) == "time"
end

@testset "outputs status axis: validate_document checks status_axis against the rule" begin
    m = _sim_meta()
    plan = outputs_model(m, "Plan")
    d = plan.datasets[1]
    plan.datasets[1] = _with(d; status_axis = "horizon")
    @test_throws "model Plan: dataset $(d.name) has status_axis \"horizon\", expected \"execution\"" IS.validate_document(
        m,
    )
    m = _sim_meta()
    emulate = outputs_model(m, "Emulate")
    emulate.datasets[1] = _with(emulate.datasets[1]; status_axis = "")
    @test_throws "model Emulate: dataset FlowVariable__Compressor has status_axis null, expected \"time\"" IS.validate_document(
        m,
    )
    ss = _ss_meta()
    model = ss.models[1]
    elevation = _with(model.datasets[1]; name = "JunctionElevation__Junction",
        entry_type = "JunctionElevation", axes = ["Junction"], chunks = [73],
        status_axis = "")
    push!(model.datasets, elevation)
    @test isnothing(IS.validate_document(ss))
    layout = only(
        d for d in IS._document_json(ss)["models"][1]["datasets"] if
        d["name"] == "JunctionElevation__Junction"
    )["layout"]
    @test haskey(layout, "status_axis")
    @test isnothing(layout["status_axis"])
    model.datasets[end] = _with(elevation; status_axis = "time")
    @test_throws "model $(model.name): dataset JunctionElevation__Junction has status_axis \"time\", expected null" IS.validate_document(
        ss,
    )
end

@testset "outputs status axis: execution_order lists every model once" begin
    m = _sim_meta()
    @test IS.get_simulation(m).execution_order == ["Plan", "Operate", "Emulate"]
    @test isnothing(IS.validate_document(m))
    push!(IS.get_simulation(m).execution_order, "Plan")
    @test_throws "execution_order lists model \"Plan\" more than once" IS.validate_document(
        m,
    )
    m = _sim_meta()
    filter!(!=("Emulate"), IS.get_simulation(m).execution_order)
    @test_throws "execution_order does not list model \"Emulate\"" IS.validate_document(m)
end

@testset "outputs status axis: status_axis crosses the wire" begin
    wire = IS.to_openapi(_flow_descriptor("FlowVariable__Pipe", [_pipe_axis()]), "m")
    @test isnothing(wire.layout.status_axis)
    @test !IS.has_status_axis(IS.from_openapi(wire, "m"))
    time = IS.TimeAxis(_STATUS_T0, Dates.Hour(1), 3)
    wire = IS.to_openapi(_flow_descriptor("FlowVariable__Pipe", [time, _pipe_axis()]), "m")
    @test wire.layout.status_axis == "time"
    @test IS.get_status_axis(IS.from_openapi(wire, "m")) == "time"
end
