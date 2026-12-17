# Tests `src/outputs/descriptor.jl`

const _DESC_T0 = Dates.DateTime(2024, 1, 1)
_desc_time_axis(n) = IS.TimeAxis(_DESC_T0, Dates.Hour(1), n)
_desc_execution_axis(n) = IS.ExecutionAxis(_DESC_T0, Dates.Day(1), n)
_desc_horizon_axis(n) = IS.HorizonAxis(Dates.Hour(1), n)
_desc_component_axis(type, n) = IS.ComponentAxis([IS.ComponentAxisColumn(type)], n)
_desc_label_axis(name, n) = IS.LabelAxis(name, fill("a", n))

@testset "outputs descriptor: entry built from plain values" begin
    d = IS.dataset_descriptor("DescFlow__TestComponent", "DescFlow",
        IS.OutputAxis[
            _desc_execution_axis(7),
            _desc_component_axis("TestComponent", 76),
            _desc_horizon_axis(48),
        ]; quantity_kind = "MassFlowRate", unit_system = IS.SU)
    @test_throws r"dataset DescFlow__TestComponent: unknown dtype \"f16\"" IS.dataset_descriptor(
        "DescFlow__TestComponent", "DescFlow",
        IS.OutputAxis[
            _desc_execution_axis(7),
            _desc_component_axis("TestComponent", 76),
            _desc_horizon_axis(48),
        ]; quantity_kind = "MassFlowRate", unit_system = IS.SU,
        dtype = "f16")
    @test isempty(IS.get_qualifiers(d)) && isempty(IS.get_annotations(d))
    @test IS.unit_system_name(d.unit_system) == "SYSTEM_BASE" && d.units == "pu"
    @test IS.get_units(d) == "pu"
    @test IS.get_quantity_kind(d) == "MassFlowRate" && IS.get_unit_system(d) === IS.SU
    @test d.chunks == [1, 76, 48] && d.fill_value == "NaN"
    @test d.axes == ["execution", "TestComponent", "horizon"]
    @test IS.dataset_path("Plan", d) == "/Plan/datasets/DescFlow__TestComponent"
    a = IS.dataset_descriptor("DescAngle__TestComponent", "DescAngle",
        IS.OutputAxis[_desc_time_axis(24), _desc_component_axis("TestComponent", 73)];
        quantity_kind = "Angle", unit_system = IS.NU, natural_units = "rad")
    @test IS.unit_system_name(a.unit_system) == "NATURAL_UNITS" && a.units == "rad"
    @test a.chunks == [24, 73]
    i = IS.dataset_descriptor("DescFlow__TestComponent", "DescFlow",
        [_desc_time_axis(3)]; quantity_kind = "MassFlowRate", unit_system = IS.SU,
        dtype = "i64")
    @test i.fill_value === Int64(0)
    b = IS.dataset_descriptor("DescFlow__TestComponent", "DescFlow",
        [_desc_time_axis(3)]; quantity_kind = "MassFlowRate", unit_system = IS.SU,
        dtype = "bool")
    @test b.fill_value === false
    @test_throws ArgumentError IS.dataset_descriptor("DescNoUnits", "DescNoUnits",
        [_desc_time_axis(1)]; quantity_kind = "Money", unit_system = IS.NU)
end

@testset "a natural units entry without natural_units is an error" begin
    @test_throws r"NoUnitsVariable" IS.dataset_descriptor(
        "no_units",
        "NoUnitsVariable",
        [_desc_time_axis(2)];
        quantity_kind = "Dimensionless",
        unit_system = IS.NU,
    )
end

@testset "outputs descriptor: no qualifiers or annotations, and zero-length axes" begin
    d = IS.dataset_descriptor(
        "DescFlag",
        "DescFlag",
        [_desc_time_axis(24)];
        quantity_kind = "Dimensionless",
        unit_system = IS.NU,
        natural_units = "1",
        dtype = "bool",
    )
    @test IS.dataset_path("ss", d) == "/ss/datasets/DescFlag"
    j = InfrastructureOutputSchemas.encode(IS.to_openapi(d, "ss"))
    @test !haskey(j, "qualifiers") && !haskey(j, "annotations")
    z = IS.dataset_descriptor("DescFlag__TestComponent", "DescFlag",
        IS.OutputAxis[_desc_execution_axis(0), _desc_component_axis("TestComponent", 0)]; quantity_kind = "Dimensionless", unit_system = IS.NU, natural_units = "1")
    @test z.chunks == [1, 1]
    @test IS._chunk_shape(IS.OutputAxis[_desc_time_axis(0), _desc_label_axis("x", 3)], 8) ==
          [1, 3]
end

@testset "outputs: dataset descriptor takes a name, qualifiers, and annotations" begin
    axes = [IS.ExecutionAxis(DateTime(2024), Hour(24), 1), IS.HorizonAxis(Hour(1), 24)]
    d = IS.dataset_descriptor(
        "FlowLimitConstraint__Pipe__ub", "FlowLimitConstraint", axes;
        quantity_kind = "CostPerEnergy", unit_system = IS.SU,
        qualifiers = Dict("bound" => "upper"),
        annotations = Dict("container" => "duals", "rank" => 2, "final" => true),
    )
    @test IS.get_name(d) == "FlowLimitConstraint__Pipe__ub"
    @test IS.get_entry_type(d) == "FlowLimitConstraint"
    @test IS.get_qualifiers(d) == Dict("bound" => "upper")
    @test IS.get_annotations(d) == Dict{String, IS.AnnotationValue}(
        "container" => "duals",
        "rank" => 2,
        "final" => true,
    )
    @test IS.dataset_path("Plan", d) == "/Plan/datasets/FlowLimitConstraint__Pipe__ub"
    @test_throws ArgumentError IS.dataset_descriptor(
        "a/b",
        "X",
        axes;
        quantity_kind = "MassFlowRate",
        unit_system = IS.SU,
    )
    @test_throws ArgumentError IS.dataset_descriptor(
        "x",
        "X",
        axes;
        quantity_kind = "MassFlowRate",
        unit_system = IS.SU,
        qualifiers = Dict("Bound" => "upper"),
    )
    @test_throws ArgumentError IS.dataset_descriptor(
        "x",
        "X",
        axes;
        quantity_kind = "MassFlowRate",
        unit_system = IS.SU,
        annotations = Dict("container" => [1]),
    )
end

@testset "outputs descriptor: an annotation JSON or Int64 cannot hold is an error" begin
    function with_weight(value)
        return IS.dataset_descriptor("flow", "Flow", [_desc_time_axis(3)];
            quantity_kind = "MassFlowRate", unit_system = IS.SU,
            annotations = Dict("weight" => value))
    end
    for value in (NaN, Inf, -Inf, NaN32, big"1e400")
        @test_throws ArgumentError with_weight(value)
        @test_throws r"dataset flow: annotation \"weight\" has the value .+, which is not a finite Float64" with_weight(
            value)
    end
    for value in (typemax(UInt64), Int128(2)^70, -big(2)^80)
        @test_throws ArgumentError with_weight(value)
        @test_throws "dataset flow: annotation \"weight\" has the value $value, which is outside the Int64 range" with_weight(
            value)
    end
    @test IS.get_annotations(with_weight(UInt64(5)))["weight"] === Int64(5)
    @test IS.get_annotations(with_weight(typemin(Int64)))["weight"] === typemin(Int64)
    @test IS.get_annotations(with_weight(1.5f0))["weight"] === 1.5
end

@testset "outputs descriptor: chunk is capped at MAX_CHUNK_BYTES" begin
    bytes(c, size) = prod(c) * size
    x, c, h, t = _desc_execution_axis,
    n -> _desc_component_axis("c", n),
    _desc_horizon_axis,
    _desc_time_axis
    # within the cap: unchanged
    @test IS._chunk_shape(IS.OutputAxis[x(7), c(76), h(48)], 8) == [1, 76, 48]
    # over the cap: horizon shrinks first, execution stays 1, component keeps its length
    ch = IS._chunk_shape(IS.OutputAxis[x(7), c(15_625), h(48)], 8)
    @test ch == [1, 15_625, 8]
    @test bytes(ch, 8) <= IS.MAX_CHUNK_BYTES
    # time shrinks before a component axis, whatever the axis order
    ch = IS._chunk_shape(IS.OutputAxis[c(15_625), t(100)], 8)
    @test ch == [15_625, 8] && bytes(ch, 8) <= IS.MAX_CHUNK_BYTES
    # horizon alone is not enough: the next axis shrinks too
    ch = IS._chunk_shape(IS.OutputAxis[x(7), c(156_250), h(48)], 8)
    @test ch == [1, 131_072, 1] && bytes(ch, 8) <= IS.MAX_CHUNK_BYTES
    # the item size counts
    @test IS._chunk_shape(IS.OutputAxis[t(312_500)], 1) == [312_500]
    @test IS._chunk_shape(IS.OutputAxis[t(2), c(2^61)], 8) == [1, 131_072]
    ch = IS._chunk_shape(IS.OutputAxis[c(65_536) for _ in 1:4], 8)
    @test ch == [1, 1, 2, 65_536] && bytes(ch, 8) <= IS.MAX_CHUNK_BYTES
    @test IS._chunk_shape(IS.OutputAxis[t(312_500)], 8) == [131_072]
    d = IS.dataset_descriptor("DescBig__TestComponent", "DescBig",
        IS.OutputAxis[x(7), _desc_component_axis("TestComponent", 15_625), h(48)];
        quantity_kind = "MassFlowRate", unit_system = IS.SU)
    @test d.chunks == [1, 15_625, 8]
end
