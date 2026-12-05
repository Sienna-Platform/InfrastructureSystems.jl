# Tests `src/outputs/descriptor.jl`

const _DESC_T0 = Dates.DateTime(2024, 1, 1)
_desc_time_axis(n) = IS.TimeAxis(_DESC_T0, Dates.Hour(1), n)
_desc_execution_axis(n) = IS.ExecutionAxis(_DESC_T0, Dates.Day(1), n)
_desc_horizon_axis(n) = IS.HorizonAxis(Dates.Hour(1), n)
_desc_component_axis(type, n) = IS.ComponentAxis([IS.ComponentAxisColumn(type, true)], n)
_desc_label_axis(name, n) = IS.LabelAxis(name, fill("a", n))

@testset "outputs descriptor: entry built from plain values" begin
    d = IS.dataset_descriptor("variables", "DescFlow", "TestComponent", "",
        IS.OutputAxis[
            _desc_execution_axis(7),
            _desc_component_axis("TestComponent", 76),
            _desc_horizon_axis(48),
        ]; quantity_kind = "MassFlowRate", unit_system = IS.SU)
    @test_throws r"unknown dtype \"f16\"" IS.dataset_descriptor("variables", "DescFlow",
        "TestComponent", "",
        IS.OutputAxis[
            _desc_execution_axis(7),
            _desc_component_axis("TestComponent", 76),
            _desc_horizon_axis(48),
        ]; quantity_kind = "MassFlowRate", unit_system = IS.SU,
        dtype = "f16")
    @test d.container == "variables" &&
          IS.dataset_key(d) == ("DescFlow", "TestComponent", "")
    @test IS.unit_system_name(d.unit_system) == "SYSTEM_BASE" && d.units == "pu"
    @test IS.get_units(d) == "pu"
    @test IS.get_quantity_kind(d) == "MassFlowRate" && IS.get_unit_system(d) === IS.SU
    @test d.chunks == [1, 76, 48] && d.fill_value == "NaN"
    @test d.axes == ["execution", "TestComponent", "horizon"]
    @test IS.dataset_path("Plan", d) == "/Plan/datasets/DescFlow__TestComponent"
    a = IS.dataset_descriptor("aux_variables", "DescAngle", "TestComponent", "",
        IS.OutputAxis[_desc_time_axis(24), _desc_component_axis("TestComponent", 73)];
        quantity_kind = "Angle", unit_system = IS.NU, natural_units = "rad")
    @test a.container == "aux_variables" &&
          IS.unit_system_name(a.unit_system) == "NATURAL_UNITS" && a.units == "rad"
    @test a.chunks == [24, 73]
    i = IS.dataset_descriptor("variables", "DescFlow", "TestComponent", "m",
        [_desc_time_axis(3)]; quantity_kind = "MassFlowRate", unit_system = IS.SU,
        dtype = "i64")
    @test i.fill_value === Int64(0) &&
          IS.dataset_path("x", i) == "/x/datasets/DescFlow__TestComponent__m"
    b = IS.dataset_descriptor("variables", "DescFlow", "TestComponent", "",
        [_desc_time_axis(3)]; quantity_kind = "MassFlowRate", unit_system = IS.SU,
        dtype = "bool")
    @test b.fill_value === false
    @test_throws ArgumentError IS.dataset_descriptor("variables", "DescNoUnits",
        "TestComponent", "",
        [_desc_time_axis(1)]; quantity_kind = "Money", unit_system = IS.NU)
end

@testset "a natural units entry without natural_units is an error" begin
    @test_throws r"NoUnitsVariable" IS.dataset_descriptor(
        "variables",
        "NoUnitsVariable",
        "",
        "",
        [_desc_time_axis(2)];
        quantity_kind = "Dimensionless",
        unit_system = IS.NU,
    )
end

@testset "outputs descriptor: no component and zero-length axes" begin
    d = IS.dataset_descriptor(
        "aux_variables",
        "DescFlag",
        "",
        "",
        [_desc_time_axis(24)];
        quantity_kind = "Dimensionless",
        unit_system = IS.NU,
        natural_units = "1",
        dtype = "bool",
    )
    @test IS.dataset_key(d)[2] == "" && IS.dataset_path("ss", d) == "/ss/datasets/DescFlag"
    @test IS.dataset_name(d) == "DescFlag"
    j = InfrastructureOutputSchemas.encode(IS.to_openapi(d, "ss"))
    @test !haskey(j, "component_type")
    m = IS.dataset_descriptor(
        "aux_variables",
        "DescFlag",
        "",
        "m",
        [_desc_time_axis(24)];
        quantity_kind = "Dimensionless",
        unit_system = IS.NU,
        natural_units = "1",
    )
    @test IS.dataset_path("ss", m) == "/ss/datasets/DescFlag__m"
    z = IS.dataset_descriptor("aux_variables", "DescFlag", "TestComponent", "",
        IS.OutputAxis[_desc_execution_axis(0), _desc_component_axis("TestComponent", 0)]; quantity_kind = "Dimensionless", unit_system = IS.NU, natural_units = "1")
    @test z.chunks == [1, 1]
    @test IS._chunk_shape(IS.OutputAxis[_desc_time_axis(0), _desc_label_axis("x", 3)], 8) ==
          [1, 3]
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
    d = IS.dataset_descriptor("variables", "DescBig", "TestComponent", "",
        IS.OutputAxis[x(7), _desc_component_axis("TestComponent", 15_625), h(48)];
        quantity_kind = "MassFlowRate", unit_system = IS.SU)
    @test d.chunks == [1, 15_625, 8]
end
