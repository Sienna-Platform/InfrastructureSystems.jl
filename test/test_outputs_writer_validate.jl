# Attribute type that defines an output label, for the success case of validate_components.
struct LabeledAttribute <: IS.SupplementalAttribute
    name::String
    internal::IS.InfrastructureSystemsInternal
end
IS.get_internal(a::LabeledAttribute) = a.internal
IS.output_label(a::LabeledAttribute) = a.name

# Tests `src/outputs/validate_components.jl`. Reuses helpers from test_outputs_writer.jl.

# Test component types whose names are the column types of the fixture axes.
struct Compressor <: IS.InfrastructureSystemsComponent
    name::String
    internal::IS.InfrastructureSystemsInternal
end
Compressor(name) = Compressor(name, IS.InfrastructureSystemsInternal())

struct CompressorReserve <: IS.InfrastructureSystemsComponent
    name::String
    internal::IS.InfrastructureSystemsInternal
end
CompressorReserve(name) = CompressorReserve(name, IS.InfrastructureSystemsInternal())

# 76 compressors take ids 1 to 76, then `nreserve` reserves take the ids after them.
function _validate_system(; nreserve = 152, renamed = 0)
    data = IS.SystemData()
    for i in 1:76
        name = i == renamed ? "other_$i" : "name_$i"
        IS.add_component!(data, Compressor(name))
    end
    for i in 1:nreserve
        IS.add_component!(data, CompressorReserve("reserve_$i"))
    end
    return data
end

function _validate_axis_data(m, data)
    ad = simulation_axis_data(m)
    compressors = [IS.get_component(data, i) for i in 1:76]
    ad[("model", "Compressor")] = IS.AxisData(
        reshape(Int64[IS.get_id(c) for c in compressors], 1, :),
        reshape(String[IS.get_name(c) for c in compressors], 1, :),
    )
    reserves = [IS.get_component(data, 76 + i) for i in 1:152]
    paired = [compressors[mod1(i, 76)] for i in 1:152]
    rows = [reserves, paired]
    ad[("model", "CompressorReserve__Compressor")] = IS.AxisData(
        Int64[IS.get_id(rows[j][i]) for j in 1:2, i in 1:152],
        String[IS.get_name(rows[j][i]) for j in 1:2, i in 1:152],
    )
    return ad
end

@testset "outputs validate: matching System passes, renamed or missing fails" begin
    m = IS.read_outputs_document(_SINGLE_JSON)
    data = _validate_system()
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = _validate_axis_data(m, data),
        systems = _bundle_systems(m), values = _all_values(m), tables = _all_tables(m))
    a = IS.open_outputs_reader(dir)
    @test IS.validate_components(a, "model", data) === nothing

    renamed = _validate_system(; renamed = 5)
    @test_throws ArgumentError IS.validate_components(a, "model", renamed)
    @test_throws r"model.*axis Compressor column 1 \(Compressor\): id 5 .*other_5.*name_5" IS.validate_components(
        a, "model", renamed)

    short = _validate_system(; nreserve = 100)
    @test_throws ArgumentError IS.validate_components(a, "model", short)
    @test_throws r"CompressorReserve__Compressor column 1 \(CompressorReserve\): id 177 " IS.validate_components(
        a, "model", short)

    @test_throws ArgumentError IS.validate_components(a, "ZZ", data)
end

@testset "outputs reader: missing ids dataset is an error" begin
    m = IS.read_outputs_document(_SINGLE_JSON)
    data = _validate_system()
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = _validate_axis_data(m, data),
        systems = _bundle_systems(m), values = _all_values(m), tables = _all_tables(m))
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        HDF5.delete_object(f, "/model/axes/Compressor/ids")
    end
    a = IS.open_outputs_reader(dir)
    @test_throws ArgumentError IS.read_axis_data(a, "model", "Compressor")
    @test_throws r"model.*Compressor" IS.read_axis_data(a, "model", "Compressor")
    @test_throws ArgumentError IS.validate_components(a, "model", data)
end

@testset "outputs validate: ids and labels must have the same size" begin
    m = IS.read_outputs_document(_SINGLE_JSON)
    data = _validate_system()
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = _validate_axis_data(m, data),
        systems = _bundle_systems(m), values = _all_values(m), tables = _all_tables(m))
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        HDF5.delete_object(f, "/model/axes/Compressor/ids")
        f["/model/axes/Compressor/ids"] = zeros(Int64, 1, 3)
    end
    a = IS.open_outputs_reader(dir)
    @test_throws ArgumentError IS.validate_components(a, "model", data)
    @test_throws "ids have size (1, 3)" IS.validate_components(a, "model", data)
end

@testset "outputs validate: stored ids and labels have the declared axis shape" begin
    m = IS.read_outputs_document(_SINGLE_JSON)
    data = _validate_system()
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = _validate_axis_data(m, data),
        systems = _bundle_systems(m), values = _all_values(m), tables = _all_tables(m))
    @test IS.validate_components(IS.open_outputs_reader(dir), "model", data) === nothing
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        for name in ("ids", "labels")
            HDF5.delete_object(f, "/model/axes/Compressor/$name")
        end
        f["/model/axes/Compressor/ids"] = zeros(Int64, 1, 0)
        f["/model/axes/Compressor/labels"] = Matrix{String}(undef, 1, 0)
    end
    a = IS.open_outputs_reader(dir)
    @test_throws ArgumentError IS.validate_components(a, "model", data)
    @test_throws "axis \"Compressor\" labels have size (1, 0), expected (1, 76)" IS.validate_components(
        a, "model", data)
end

# A reader of a one-model artifact whose only axis has columns of the given component types.
# `ids` and `labels` have size (ncols, N).
function _one_axis_reader(types::Vector{String}, ids, labels)
    n = size(ids, 2)
    axis = IS.ComponentAxis([IS.ComponentAxisColumn(t) for t in types], n)
    uuid = "11111111-2222-3333-4444-555555555555"
    model = IS.OutputsModel(;
        name = "model", model_type = "emulation", source_data_uuid = uuid,
        supports_realized_values_post_calculation = false,
        settings = Dict{String, Any}(), axes = IS.OutputAxis[axis],
        datasets = IS.OutputDataset[],
    )
    doc = IS.OutputsDocument(
        "single", IS.ProducerInfo("Test", "0.1.0", "julia $VERSION"),
        Dict(uuid => IS.system_bundle_dirname(uuid)), [model],
    )
    dir = mktempdir()
    IS.write_outputs(dir, doc;
        axis_data = Dict(("model", IS.axis_name(axis)) => IS.AxisData(ids, labels)),
        systems = Dict(uuid => _MockSystem()),
        values = Dict{Tuple{String, String}, Any}(),
        tables = Dict{Tuple{String, String}, Any}())
    return IS.open_outputs_reader(dir)
end

@testset "outputs validate: ids resolve to supplemental attributes" begin
    data = _validate_system()
    attr = IS.GeographicInfo()
    IS.add_supplemental_attribute!(data, IS.get_component(data, 1), attr)
    @test !iszero(IS.get_id(attr))
    @test_throws "GeographicInfo has no output label" IS.output_label(attr)
    # an attribute id in a column of another type fails the type check
    a = _one_axis_reader(["Compressor"], Int64[1 IS.get_id(attr)], ["name_1" "x"])
    @test_throws r"column 1 \(Compressor\): id \d+ is a GeographicInfo" IS.validate_components(
        a, "model", data)
    # an id of neither kind
    a = _one_axis_reader(["Compressor"], Int64[1 100_000], ["name_1" "x"])
    @test_throws "id 100000 is neither a component nor a supplemental attribute" IS.validate_components(
        a, "model", data)
    # a column typed as the attribute resolves it, and IS has no label rule for its type
    a = _one_axis_reader(
        ["GeographicInfo"],
        reshape(Int64[IS.get_id(attr)], 1, 1),
        ["x"][:, :],
    )
    @test_throws "GeographicInfo has no output label" IS.validate_components(
        a, "model", data)
end

@testset "outputs validate: an attribute type with an output label validates" begin
    data = _validate_system()
    attr = LabeledAttribute("fault_1", IS.InfrastructureSystemsInternal())
    IS.add_supplemental_attribute!(data, IS.get_component(data, 1), attr)
    id = IS.get_id(attr)
    a = _one_axis_reader(["LabeledAttribute"], reshape(Int64[id], 1, 1), ["fault_1"][:, :])
    @test IS.validate_components(a, "model", data) === nothing
    a = _one_axis_reader(["LabeledAttribute"], reshape(Int64[id], 1, 1), ["wrong"][:, :])
    @test_throws "is named fault_1 in the System, label is wrong" IS.validate_components(
        a, "model", data)
end

@testset "outputs: component axis data needs ids for every column" begin
    @test_throws ArgumentError IS.AxisData(zeros(Int64, 0, 0), ["a" "b"])
    @test_throws r"ids have size \(0, 0\).*labels have size \(1, 2\)" IS.AxisData(
        zeros(Int64, 0, 0), ["a" "b"])
    @test IS.get_ids(IS.AxisData([1 2], ["a" "b"])) == [1 2]
    # the writer rejects data whose columns or length differ from the axis
    m = IS.read_outputs_document(_SINGLE_JSON)
    ad = simulation_axis_data(m)
    ad[("model", "Compressor")] = IS.AxisData(zeros(Int64, 2, 76), fill("x", 2, 76))
    @test_throws r"axis \"Compressor\" labels have size \(2, 76\), expected \(1, 76\)" IS.write_outputs(
        mktempdir(), m; axis_data = ad, systems = _bundle_systems(m),
        values = _all_values(m), tables = _all_tables(m))
end

@testset "outputs: a column whose entity has another type fails validation" begin
    data = IS.SystemData()
    IS.add_component!(data, IS.AdditionalTestComponent("other", 1))
    id = IS.get_id(IS.get_component(IS.AdditionalTestComponent, data, "other"))
    a = _one_axis_reader(["TestComponent"], reshape(Int64[id], 1, 1), ["other"][:, :])
    err = try
        IS.validate_components(a, "model", data)
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    for part in ("model model", "axis TestComponent", "column 1 (TestComponent)",
        "id $id", "AdditionalTestComponent")
        @test occursin(part, err.msg)
    end
    # a matching type passes
    IS.add_component!(data, IS.TestComponent("one", 1))
    id = IS.get_id(IS.get_component(IS.TestComponent, data, "one"))
    a = _one_axis_reader(["TestComponent"], reshape(Int64[id], 1, 1), ["one"][:, :])
    @test IS.validate_components(a, "model", data) === nothing
    # every column is checked, not only the first
    id2 = IS.get_id(IS.get_component(IS.AdditionalTestComponent, data, "other"))
    a = _one_axis_reader(["TestComponent", "TestComponent"],
        reshape(Int64[id, id2], 2, 1), reshape(["one", "other"], 2, 1))
    @test_throws r"column 2 \(TestComponent\): id \d+ is a AdditionalTestComponent" IS.validate_components(
        a, "model", data)
end

struct ParamComponent{T} <: IS.InfrastructureSystemsComponent
    name::String
    internal::IS.InfrastructureSystemsInternal
end
ParamComponent{T}(name) where {T} =
    ParamComponent{T}(name, IS.InfrastructureSystemsInternal())

@testset "outputs: a parametric entity passes the type check by name" begin
    data = IS.SystemData()
    comp = ParamComponent{Int}("p1")
    IS.add_component!(data, comp)
    @test string(typeof(comp)) != "ParamComponent"
    id = IS.get_id(comp)
    a = _one_axis_reader(["ParamComponent"], reshape(Int64[id], 1, 1), ["p1"][:, :])
    @test IS.validate_components(a, "model", data) === nothing
end

@testset "outputs: a zero-length component axis writes and validates" begin
    data = IS.SystemData()
    ids = zeros(Int64, 1, 0)
    labels = Matrix{String}(undef, 1, 0)
    a = _one_axis_reader(["TestComponent"], ids, labels)
    axis = only(IS.get_axes(only(IS.get_models(IS.get_document(a)))))
    @test IS.axis_length(axis) == 0
    ad = IS.read_axis_data(a, "model", "TestComponent")
    @test size(IS.get_ids(ad)) == (1, 0)
    @test size(IS.get_labels(ad)) == (1, 0)
    @test IS.validate_components(a, "model", data) === nothing
end
