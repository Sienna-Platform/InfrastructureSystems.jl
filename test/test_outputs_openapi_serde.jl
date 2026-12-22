const _IOS = InfrastructureOutputSchemas

_decoded(kind) =
    _IOS.decode(_IOS.OutputsDocument, JSON.parse(read(outputs_fixture(kind), String)))
_decode_file(path) = IS._decode_document(JSON.parse(read(path, String)))

@testset "outputs serde: the fixtures round trip" begin
    for kind in ("single", "simulation", "steady_state", "contingency_analysis")
        x = _decoded(kind)
        doc = IS.from_openapi(x)
        @test typeof(doc) == IS.OutputsDocument
        @test _IOS.encode(IS.to_openapi(doc)) == _IOS.encode(x)
        @test IS._encode_document(IS._decode_document(IS._encode_document(doc))) ==
              IS._encode_document(doc)
    end
end

@testset "outputs serde: to_openapi derives kind, group, and path" begin
    t0 = DateTime(2024, 1, 1)
    time_axis = IS.to_openapi(IS.TimeAxis(t0, Dates.Hour(1), 3), "m")
    @test time_axis.kind == "time"
    @test time_axis.group == "/m/axes/time"
    @test time_axis.resolution == "PT1H"
    @test time_axis.initial_timestamp == "2024-01-01T00:00:00"
    component = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 2)
    @test IS.to_openapi(component, "m").group == "/m/axes/Pipe"
    @test typeof(IS.to_openapi(component, "m").subset) == IS.OpenAPI.Runtime.Absent
    dataset = IS.OutputDataset(
        "pipe_flow", "FlowVariable", Dict{String, String}(),
        Dict{String, IS.AnnotationValue}(), ["time", "Pipe"], "f64", "NaN",
        "VolumeFlow", IS.NU, "m3/s", [3, 2], ["shuffle"], "time",
    )
    wire = IS.to_openapi(dataset, "m")
    @test wire.path == "/m/datasets/pipe_flow"
    @test typeof(wire.qualifiers) == IS.OpenAPI.Runtime.Absent
    @test typeof(wire.annotations) == IS.OpenAPI.Runtime.Absent
    @test string(wire.unit_system) == "NATURAL_UNITS"
    @test wire.layout.chunks == [3, 2]
    @test wire.layout.status_axis == "time"
    table = IS.OutputTable("stats", 2, [IS.OutputColumn("execution", "i64")])
    @test IS.to_openapi(table, "m").group == "/m/tables/stats"
end

@testset "outputs serde: from_openapi rejects a wrong derived field" begin
    path = outputs_fixture_with("simulation") do raw
        first(
            a for a in raw["models"][1]["axes"] if a["kind"] == "execution"
        )["group"] = "/Plan/axes/other"
    end
    @test_throws ArgumentError _decode_file(path)
    @test_throws r"has group \"/Plan/axes/other\", expected" _decode_file(path)
    path = outputs_fixture_with("simulation") do raw
        raw["models"][1]["datasets"][1]["path"] = "/Plan/datasets/Other"
    end
    @test_throws r"has path \"/Plan/datasets/Other\", expected" _decode_file(path)
    path = outputs_fixture_with("simulation") do raw
        raw["models"][1]["tables"][1]["group"] = "/Plan/tables/other"
    end
    @test_throws r"has group \"/Plan/tables/other\", expected" _decode_file(path)
    path = outputs_fixture_with("simulation") do raw
        first(
            a for a in raw["models"][1]["axes"] if a["kind"] == "execution"
        )["initial_timestamp"] = "2024-13-01T00:00:00"
    end
    @test_throws r"initial_timestamp \"2024-13-01T00:00:00\" is not a valid date" _decode_file(
        path,
    )
end

@testset "outputs serde: a different spelling reads to the canonical value" begin
    canonical = IS.from_openapi(_decoded("simulation"))
    path = outputs_fixture_with("simulation") do raw
        execution = first(a for a in raw["models"][1]["axes"] if a["kind"] == "execution")
        execution["interval"] = "P000000001D"
        component =
            first(a for a in raw["models"][1]["axes"] if a["kind"] == "component")
        component["subset"] = ""
    end
    doc = _decode_file(path)
    @test _IOS.encode(IS.to_openapi(doc)) == _IOS.encode(IS.to_openapi(canonical))
    path = outputs_fixture_with("simulation") do raw
        execution = first(a for a in raw["models"][1]["axes"] if a["kind"] == "execution")
        execution["initial_timestamp"] = "2024-01-01T00:00:00.5"
    end
    doc = _decode_file(path)
    axis = first(a for a in doc.models[1].axes if IS.axis_name(a) == "execution")
    @test IS.get_initial_timestamp(axis) == DateTime(2024, 1, 1, 0, 0, 0, 500)
    @test tryparse(DateTime, IS.to_openapi(axis, "Plan").initial_timestamp) ==
          DateTime(2024, 1, 1, 0, 0, 0, 500)
    path = outputs_fixture_with(raw -> (raw["models"][1]["tables"] = []), "single")
    doc = _decode_file(path)
    @test isempty(doc.models[1].tables)
    @test typeof(IS.to_openapi(doc).models[1].tables) == IS.OpenAPI.Runtime.Absent
end

@testset "outputs serde: unit systems, status, and simulation" begin
    @test IS.unit_system_name(IS.SU) == "SYSTEM_BASE"
    @test IS.unit_system_name(IS.CU) == "COMPONENT_BASE"
    @test IS.unit_system_name(IS.NU) == "NATURAL_UNITS"
    single = IS.from_openapi(_decoded("single"))
    @test typeof(single.simulation) == IS.Simulation.NoSimulation
    @test typeof(IS.to_openapi(single).simulation) == IS.OpenAPI.Runtime.Absent
    simulation = IS.from_openapi(_decoded("simulation"))
    @test typeof(simulation.simulation) == IS.Simulation.SimulationParams
    @test simulation.simulation.step_resolution == Dates.Millisecond(Dates.Day(1))
    @test typeof(simulation.status) == IS.Simulation.RunStatus.Value
end

@testset "outputs serde: reading an integer outside the Int64 range is an error" begin
    where_ = "model model: dataset FlowVariable__Compressor"
    for value in (big(typemax(Int64)) + 1, big(typemin(Int64)) - 1)
        path = outputs_fixture_with("single") do raw
            raw["models"][1]["datasets"][1]["fill_value"] = value
        end
        @test_throws ArgumentError IS.read_outputs_document(path)
        @test_throws "$where_: fill_value is $value, which is outside the Int64 range" IS.read_outputs_document(
            path)
        path = outputs_fixture_with("single") do raw
            raw["models"][1]["datasets"][1]["annotations"]["weight"] = value
        end
        @test_throws ArgumentError IS.read_outputs_document(path)
        @test_throws "$where_: annotation \"weight\" is $value, which is outside the Int64 range" IS.read_outputs_document(
            path)
    end
    path = outputs_fixture_with("single") do raw
        raw["models"][1]["datasets"][1]["annotations"]["weight"] = typemax(Int64)
        raw["models"][1]["datasets"][1]["annotations"]["floor"] = typemin(Int64)
    end
    dataset = first(IS.get_datasets(outputs_model(IS.read_outputs_document(path), "model")))
    @test IS.get_annotations(dataset)["weight"] === typemax(Int64)
    @test IS.get_annotations(dataset)["floor"] === typemin(Int64)
end

@testset "outputs serde: reading a float outside the Float64 range is an error" begin
    where_ = "model model: dataset FlowVariable__Compressor"
    for (value, text) in
        ((parse(BigFloat, "1e400"), "1e+400"), (parse(BigFloat, "-1.8e308"), "-1.8e+308"))
        path = outputs_fixture_with("single") do raw
            raw["models"][1]["datasets"][1]["fill_value"] = value
        end
        @test_throws ArgumentError IS.read_outputs_document(path)
        @test_throws "$where_: fill_value is $text, which is outside the Float64 range" IS.read_outputs_document(
            path)
        path = outputs_fixture_with("single") do raw
            raw["models"][1]["datasets"][1]["annotations"]["weight"] = value
        end
        @test_throws ArgumentError IS.read_outputs_document(path)
        @test_throws "$where_: annotation \"weight\" is $text, which is outside the Float64 range" IS.read_outputs_document(
            path)
    end
    path = outputs_fixture_with("single") do raw
        raw["models"][1]["datasets"][1]["annotations"]["weight"] = floatmax(Float64)
        raw["models"][1]["datasets"][1]["annotations"]["floor"] = -floatmax(Float64)
    end
    dataset = first(IS.get_datasets(outputs_model(IS.read_outputs_document(path), "model")))
    @test IS.get_annotations(dataset)["weight"] === floatmax(Float64)
    @test IS.get_annotations(dataset)["floor"] === -floatmax(Float64)
end

@testset "outputs serde: qualifiers and annotations keep their value types" begin
    doc = IS.read_outputs_document(outputs_fixture("single"))
    model = outputs_model(doc, "model")
    annotations = Dict{String, IS.AnnotationValue}(
        "container" => "variables",
        "rank" => 2,
        "weight" => 0.5,
        "final" => true,
    )
    model.datasets[1] = _with(
        model.datasets[1];
        qualifiers = Dict("bound" => "upper"),
        annotations = annotations,
    )
    back = first(
        outputs_model(IS._decode_document(IS._encode_document(doc)), "model").datasets,
    )
    @test IS.get_qualifiers(back) == Dict("bound" => "upper")
    for (key, value) in annotations
        @test IS.get_annotations(back)[key] === value
    end
end

@testset "outputs serde: attachments round trip" begin
    a = IS.OutputAttachment(; name = "factors", format = "test_format", format_version = 2)
    doc = IS.read_outputs_document(outputs_fixture("single"))
    i = outputs_model_index(doc, "model")
    plain = IS.to_openapi(doc.models[i])
    @test typeof(plain.attachments) == IS.OpenAPI.Runtime.Absent
    doc.models[i] = _with(doc.models[i]; attachments = [a])
    wire = IS.to_openapi(doc.models[i]).attachments
    @test length(wire) == 1
    @test wire[1].name == "factors"
    @test wire[1].format == "test_format"
    @test wire[1].format_version == 2
    back = IS._decode_document(IS._encode_document(doc))
    @test IS.get_attachments(outputs_model(back, "model")) == [a]
    path = outputs_fixture_with("single") do raw
        raw["models"][1]["attachments"] = [
            Dict("name" => "factors", "format" => "test_format", "format_version" => 2),
        ]
    end
    @test IS.get_attachments(outputs_model(_decode_file(path), "model")) == [a]
end
