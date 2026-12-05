# Tests `src/outputs/axes.jl`

_column(t) = IS.ComponentAxisColumn(t, true)

@testset "axis names derive from content" begin
    @test IS.axis_name(IS.ComponentAxis([_column("Compressor")], 76)) ==
          "Compressor"
    @test IS.axis_name(
        IS.ComponentAxis([_column("CompressorReserve"), _column("Compressor")], 152),
    ) == "CompressorReserve__Compressor"
    @test IS.axis_name(IS.ComponentAxis([_column("Pipe")], 10, "monitored")) ==
          "Pipe__monitored"
    horizon = IS.HorizonAxis(Dates.Hour(1), 48)
    @test IS.axis_length(horizon) == 48
    label = IS.LabelAxis("port", ["a", "b"])
    @test IS.axis_length(label) == 2
    @test IS.axis_name(label) == "port"
end

_label_axis(name) = IS.LabelAxis(name, ["a"])

@testset "the outputs fixtures validate" begin
    for name in ("simulation", "single")
        m = IS.read_outputs_document(outputs_fixture(name))
        @test IS.validate_document(m) === nothing
    end
end

@testset "a dataset axis name must match an axis" begin
    m = IS.read_outputs_document(outputs_fixture("simulation"))
    for d in outputs_model(m, "Plan").datasets
        replace!(d.axes, "Compressor" => "comp")
    end
    @test_throws ArgumentError IS.validate_document(m)
    @test_throws r"Plan.*axis \"comp\" absent" IS.validate_document(m)
end

@testset "model and axis names are unique" begin
    base() = IS.read_outputs_document(outputs_fixture("simulation"))
    m = base()
    push!(m.models, outputs_model(m, "Plan"))
    @test_throws ArgumentError IS.validate_document(m)
    @test_throws r"duplicate model name \"Plan\"" IS.validate_document(m)
    m = base()
    plan = outputs_model(m, "Plan")
    push!(plan.axes, outputs_axis(plan, "Compressor"))
    @test_throws ArgumentError IS.validate_document(m)
    @test_throws r"model Plan: duplicate axis name \"Compressor\"" IS.validate_document(
        m,
    )
    # The schema reserves the name before the duplicate rule sees it.
    m = base()
    push!(outputs_model(m, "Plan").axes, _label_axis("execution"))
    expect_schema_invalid(m, r"LabelAxis\s+/name: not")
end

@testset "label axis name rules" begin
    @test IS.validate_document(
        IS.read_outputs_document(outputs_fixture("contingency_analysis")),
    ) ===
          nothing
    for (fixture, name, rx) in (
        ("simulation", "time", r"/name: not"),
        ("contingency_analysis", "execution", r"/name: not"),
        ("contingency_analysis", "horizon", r"/name: not"),
        ("contingency_analysis", "Bad Key", r"/name: pattern"),
        ("contingency_analysis", "1st", r"/name: pattern"),
        ("contingency_analysis", "a/b", r"/name: pattern"),
        ("contingency_analysis", "", r"/name: pattern"),
    )
        m = IS.read_outputs_document(outputs_fixture(fixture))
        push!(m.models[1].axes, _label_axis(name))
        expect_schema_invalid(m, rx)
    end
end

@testset "every structural rule has a failing case" begin
    base() = IS.read_outputs_document(outputs_fixture("simulation"))
    first_ds(m) = first(outputs_model(m, "Plan").datasets)
    set_first_ds!(m, d) = (outputs_model(m, "Plan").datasets[1] = d)
    # Cases that the cross-reference rules of IS reject.
    is_cases = [
        ("axis ref", m -> push!(first_ds(m).axes, "Nope")),
        ("chunk rank", m -> push!(first_ds(m).chunks, 1)),
        ("duplicate tuple", m -> push!(outputs_model(m, "Plan").datasets, first_ds(m))),
        ("execution_order", m -> push!(IS.get_simulation(m).execution_order, "XX")),
        (
            "component_type without component axis",
            m -> set_first_ds!(
                m,
                _with(first_ds(m); axes = ["execution"], chunks = [1]),
            ),
        ),
        (
            "component_type differs from axis",
            m -> set_first_ds!(m, _with(first_ds(m); component_type = "Other")),
        ),
    ]
    for (label, mutate!) in is_cases
        m = base()
        mutate!(m)
        @testset "$label" begin
            @test_throws ArgumentError IS.validate_document(m)
        end
    end
    # Cases that the outputs schema rejects.
    schema_cases = [
        (
            "two execution axes",
            m -> (
                push!(first_ds(m).axes, "execution"); push!(first_ds(m).chunks, 1)
            ),
            r"/axes: uniqueItems",
        ),
        (
            "horizon without execution",
            m -> (
                filter!(!=("execution"), first_ds(m).axes); pop!(first_ds(m).chunks)
            ),
            r"/axes: contains",
        ),
        (
            "meta with double underscore",
            m -> set_first_ds!(m, _with(first_ds(m); meta = "a__b")),
            r"/meta: not",
        ),
        (
            "entry_type not a type name",
            m -> set_first_ds!(m, _with(first_ds(m); entry_type = "bad name")),
            r"/entry_type: pattern",
        ),
        (
            "system uuid",
            m -> empty!(m.systems),
            r"/systems: minProperties|: minProperties",
        ),
        (
            "label name",
            m -> push!(outputs_model(m, "Plan").axes, _label_axis("Bad Key")),
            r"/name: pattern",
        ),
    ]
    for (label, mutate!, rx) in schema_cases
        m = base()
        mutate!(m)
        @testset "$label" begin
            expect_schema_invalid(m, rx)
        end
    end
    # Enum fields cannot hold another value in Julia: the JSON reader rejects them.
    for (label, value) in (("missing container", ""), ("bad container", "x"))
        @testset "$label" begin
            path = outputs_fixture_with("simulation") do raw
                raw["models"][1]["datasets"][1]["container"] = value
            end
            expect_schema_invalid(path, r"/container: enum")
        end
    end

    # IS derives `kind`, `group`, and `path`: a file that gives another value does not read.
    @testset "path of another dataset" begin
        path = outputs_fixture_with("simulation") do raw
            raw["models"][1]["datasets"][1]["path"] = "/Plan/datasets/Other"
        end
        @test_throws ArgumentError IS.read_outputs_document(path)
    end
    @testset "bad path" begin
        path = outputs_fixture_with("simulation") do raw
            raw["models"][1]["datasets"][1]["path"] = "/Plan/x"
        end
        expect_schema_invalid(path, r"/path: pattern")
    end
    @testset "axis kind differs from type" begin
        path = outputs_fixture_with("simulation") do raw
            raw["models"][1]["axes"][2]["kind"] = "time"
        end
        expect_schema_invalid(path, r"/axes/1: oneOf")
    end

    m = IS.read_outputs_document(outputs_fixture("single"))
    @test IS.validate_document(m) === nothing
    bad = _with(m; kind = "simulation")
    expect_schema_invalid(bad, r": required")
end

@testset "simulation parameters need kind simulation" begin
    m = IS.read_outputs_document(outputs_fixture("simulation"))
    bad = _with(m; kind = "single")
    expect_schema_invalid(bad, r"OutputsDocument\s+: not")
end
