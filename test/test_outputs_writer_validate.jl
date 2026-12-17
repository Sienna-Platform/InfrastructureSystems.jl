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

@testset "outputs reader: a component axis needs labels of the size of its ids" begin
    m = IS.read_outputs_document(_SINGLE_JSON)
    data = _validate_system()
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = _validate_axis_data(m, data),
        systems = _bundle_systems(m), values = _all_values(m), tables = _all_tables(m))
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        HDF5.delete_object(f, "/model/axes/Compressor/labels")
    end
    a = IS.open_outputs_reader(dir)
    @test_throws ArgumentError IS.read_axis_data(a, "model", "Compressor")
    @test_throws "model model: axis Compressor has no labels HDF5 dataset" IS.read_axis_data(
        a, "model", "Compressor")
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        f["/model/axes/Compressor/labels"] = fill("x", 1, 3)
    end
    @test_throws ArgumentError IS.read_axis_data(a, "model", "Compressor")
    @test_throws "model model: axis Compressor: ids have size (1, 76) and labels have size (1, 3)" IS.read_axis_data(
        a, "model", "Compressor")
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

# Test entity type for the members of an aggregate axis.
struct Pipe <: IS.InfrastructureSystemsComponent
    name::String
    internal::IS.InfrastructureSystemsInternal
end
Pipe(name) = Pipe(name, IS.InfrastructureSystemsInternal())

@testset "outputs: aggregate axis data stores members by row" begin
    d = IS.AggregateAxisData(
        ["j1_j2_twin", "p7"], [[11, 12], [13]], [["Pipe", "Compressor"], ["Pipe"]],
    )
    @test d.member_offsets == [0, 2, 3]
    @test collect(IS.get_member_ids(d, 1)) == [11, 12]
    @test collect(IS.get_member_types(d, 1)) == ["Pipe", "Compressor"]
    @test collect(IS.get_member_ids(d, 2)) == [13]
    @test IS.get_labels(d) == ["j1_j2_twin", "p7"]
    @test_throws ArgumentError IS.AggregateAxisData(["g"], [Int64[]], [String[]])
    @test_throws ArgumentError IS.AggregateAxisData(["g"], [[1, 2]], [["Pipe"]])
    @test_throws r"row 2.*1 ids and 2 types" IS.AggregateAxisData(
        ["a", "b"], [[1, 2], [3]], [["Pipe", "Pipe"], ["Pipe", "Pipe"]])
    @test_throws ArgumentError IS.AggregateAxisData(["a"], [[1]], [["Pipe"], ["Pipe"]])
    # the four-field constructor checks the offsets
    ids = Int64[1, 2]
    types = ["Pipe", "Pipe"]
    @test_throws r"member_offsets has 3 entries, expected 2" IS.AggregateAxisData(
        ["a"], ids, Int64[0, 1, 2], types)
    @test_throws r"first member offset" IS.AggregateAxisData(["a"], ids, Int64[1, 2], types)
    @test_throws r"strictly increasing" IS.AggregateAxisData(
        ["a", "b"], ids, Int64[0, 0, 2], types)
    @test_throws r"last member offset" IS.AggregateAxisData(["a"], ids, Int64[0, 1], types)
    @test_throws r"2 member ids and 1 member types" IS.AggregateAxisData(
        ["a"], ids, Int64[0, 2], ["Pipe"])
    @test IS.AggregateAxisData(["a"], ids, Int64[0, 2], types).member_ids == ids
end

@testset "outputs: aggregate axis name takes the subset" begin
    @test IS.axis_name(IS.AggregateAxis("pipe_groups", 2)) == "pipe_groups"
    @test IS.axis_name(IS.AggregateAxis("pipe_groups", 2, "ub")) == "pipe_groups__ub"
    @test IS.axis_length(IS.AggregateAxis("pipe_groups", 2)) == 2
    @test IS.takes_axis_data(IS.AggregateAxis("pipe_groups", 2))
end

# Pipes take ids 1 to 3, the compressor takes id 4.
function _aggregate_system()
    data = IS.SystemData()
    for name in ("p1", "p2", "p3")
        IS.add_component!(data, Pipe(name))
    end
    IS.add_component!(data, Compressor("c1"))
    return data
end

function _aggregate_data(data; second_member = "p2")
    p1 = IS.get_component(Pipe, data, "p1")
    p2 = IS.get_component(Pipe, data, second_member)
    c1 = IS.get_component(Compressor, data, "c1")
    return IS.AggregateAxisData(
        ["p1_c1_twin", "p2"],
        [[IS.get_id(p1), IS.get_id(c1)], [IS.get_id(p2)]],
        [["Pipe", "Compressor"], ["Pipe"]],
    )
end

# A model with the given axis and no datasets, written with `axis_data` under the axis name.
function _one_model_writer_args(axis, axis_data)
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
    return doc,
    (;
        axis_data = Dict{Tuple{String, String}, IS.AbstractAxisData}(
            ("model", IS.axis_name(axis)) => axis_data,
        ),
        systems = Dict(uuid => _MockSystem()),
        values = Dict{Tuple{String, String}, Any}(),
        tables = Dict{Tuple{String, String}, Any}(),
    )
end

function _aggregate_reader(axis, axis_data)
    doc, kwargs = _one_model_writer_args(axis, axis_data)
    dir = mktempdir()
    IS.write_outputs(dir, doc; kwargs...)
    return IS.open_outputs_reader(dir)
end

@testset "outputs: aggregate axis writes, reads back, and validates" begin
    data = _aggregate_system()
    written = _aggregate_data(data)
    axis = IS.AggregateAxis("pipe_groups", 2)
    a = _aggregate_reader(axis, written)
    @test IS.get_axis(a, "model", "pipe_groups") == axis
    read_back = IS.read_axis_data(a, "model", "pipe_groups")
    @test read_back isa IS.AggregateAxisData
    for field in fieldnames(IS.AggregateAxisData)
        @test getfield(read_back, field) == getfield(written, field)
    end
    @test collect(IS.get_member_types(read_back, 1)) == ["Pipe", "Compressor"]
    @test IS.validate_components(a, "model", data) === nothing

    # a subset axis stores its data under the axis name with the subset
    sub = IS.AggregateAxis("pipe_groups", 2, "ub")
    a = _aggregate_reader(sub, written)
    @test IS.read_axis_data(a, "model", "pipe_groups__ub").member_ids == written.member_ids
    @test IS.validate_components(a, "model", data) === nothing

    # a member whose entity type differs from member_types fails with axis, row, label, and id
    a = _aggregate_reader(axis, written)
    wrong = _aggregate_system()
    IS.add_component!(wrong, Compressor("c2"))
    c2 = IS.get_component(Compressor, wrong, "c2")
    bad = IS.AggregateAxisData(
        ["p1_c1_twin", "p2"],
        [[IS.get_id(IS.get_component(Pipe, wrong, "p1")), IS.get_id(c2)],
            [IS.get_id(c2)]],
        [["Pipe", "Compressor"], ["Pipe"]],
    )
    a = _aggregate_reader(axis, bad)
    err = try
        IS.validate_components(a, "model", wrong)
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    for part in ("model model", "axis pipe_groups", "row 2", "p2", "id $(IS.get_id(c2))",
        "Compressor", "Pipe")
        @test occursin(part, err.msg)
    end
    # a member id that names nothing fails
    missing_id = IS.AggregateAxisData(["g", "h"], [[1], [99_999]], [["Pipe"], ["Pipe"]])
    a = _aggregate_reader(axis, missing_id)
    @test_throws r"axis pipe_groups row 2.*id 99999 is neither" IS.validate_components(
        a, "model", data)
end

@testset "outputs: the writer rejects the wrong axis data kind" begin
    data = _aggregate_system()
    axis = IS.AggregateAxis("pipe_groups", 2)
    doc, kwargs = _one_model_writer_args(axis, IS.AxisData([1 2], ["a" "b"]))
    @test_throws r"model model: axis \"pipe_groups\" is an aggregate axis.*AxisData" IS.write_outputs(
        mktempdir(), doc; kwargs...)
    comp = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 2)
    doc, kwargs = _one_model_writer_args(comp, _aggregate_data(data))
    @test_throws r"model model: axis \"Pipe\" is a component axis.*AggregateAxisData" IS.write_outputs(
        mktempdir(), doc; kwargs...)
    # the data must have one label per row
    doc, kwargs = _one_model_writer_args(
        IS.AggregateAxis("pipe_groups", 3), _aggregate_data(data))
    @test_throws r"axis \"pipe_groups\" has 2 labels, expected 3" IS.write_outputs(
        mktempdir(), doc; kwargs...)
end

@testset "outputs: an aggregate axis round-trips through the document" begin
    axis = IS.AggregateAxis("pipe_groups", 2, "ub")
    doc, _ = _one_model_writer_args(axis, _aggregate_data(_aggregate_system()))
    path = joinpath(mktempdir(), "outputs.json")
    IS.write_outputs_document(path, doc)
    back = IS.read_outputs_document(path)
    @test only(IS.get_axes(only(IS.get_models(back)))) == axis
    @test_throws r"group" IS.from_openapi(
        IS.InfrastructureOutputSchemas.Axis(
            IS.InfrastructureOutputSchemas.AggregateAxis(; kind = "aggregate",
                name = "pipe_groups", length = 2, group = "/model/axes/other"),
        ), "model")
end

@testset "outputs: an aggregate axis with no rows writes and validates" begin
    empty = IS.AggregateAxisData(String[], Vector{Int64}[], Vector{String}[])
    a = _aggregate_reader(IS.AggregateAxis("pipe_groups", 0), empty)
    @test isempty(IS.get_labels(IS.read_axis_data(a, "model", "pipe_groups")))
    @test IS.validate_components(a, "model", IS.SystemData()) === nothing
end

@testset "outputs: aggregate member types are type names without parameters" begin
    bad = IS.AggregateAxisData(["g"], [[1]], [["Pipe{Int}"]])
    doc, kwargs = _one_model_writer_args(IS.AggregateAxis("pipe_groups", 1), bad)
    @test_throws r"axis \"pipe_groups\" member type 1 is \"Pipe\{Int\}\"" IS.write_outputs(
        mktempdir(), doc; kwargs...)
    newline = IS.AggregateAxisData(["g"], [[1]], [["Pipe\n"]])
    doc, kwargs = _one_model_writer_args(IS.AggregateAxis("pipe_groups", 1), newline)
    @test_throws r"axis \"pipe_groups\" member type 1 is \"Pipe\n\"" IS.write_outputs(
        mktempdir(), doc; kwargs...)
end

@testset "outputs: a missing aggregate axis HDF5 dataset is an error" begin
    a = _aggregate_reader(
        IS.AggregateAxis("pipe_groups", 2), _aggregate_data(_aggregate_system()))
    HDF5.h5open(joinpath(IS.get_directory(a), "outputs.h5"), "r+") do f
        HDF5.delete_object(f, "/model/axes/pipe_groups/member_offsets")
    end
    @test_throws r"model model: axis pipe_groups has no member_offsets" IS.read_axis_data(
        a, "model", "pipe_groups")
end

# Write `doc` with zero values in every dataset and return its reader.
function _rule_reader(doc, axis_data)
    dir = mktempdir()
    IS.write_outputs(dir, doc; axis_data = axis_data, values = _all_values(doc),
        tables = _all_tables(doc), systems = _bundle_systems(doc))
    return IS.open_outputs_reader(dir)
end

# Axis data of a one-column component axis that holds the components of type `T` named `names`.
function _named_axis_data(::Type{T}, data, names) where {T}
    components = [IS.get_component(T, data, name) for name in names]
    return IS.AxisData(
        reshape(Int64[IS.get_id(c) for c in components], 1, :),
        reshape(String[IS.get_name(c) for c in components], 1, :),
    )
end

@testset "outputs: datasets on one zero-length axis are accepted" begin
    reserves = IS.ComponentAxis(
        [IS.ComponentAxisColumn("CompressorReserve"), IS.ComponentAxisColumn("Compressor")],
        0,
    )
    doc = _rule_doc(
        IS.OutputAxis[reserves],
        [_rule_dataset("A__T__1", "A", reserves), _rule_dataset("A__T__2", "A", reserves)],
    )
    @test IS.validate_document(doc) === nothing
    empty = IS.AxisData(zeros(Int64, 2, 0), Matrix{String}(undef, 2, 0))
    reader = _rule_reader(doc, Dict(("model", "CompressorReserve__Compressor") => empty))
    @test IS.validate_components(reader, "model", IS.SystemData()) === nothing
    # one zero-length axis among the component and aggregate axes leaves no rows
    compressors = _compressor_axis(3)
    doc = _rule_doc(
        IS.OutputAxis[compressors, reserves],
        [
            _rule_dataset("B__1", "B", compressors, reserves),
            _rule_dataset("B__2", "B", compressors, reserves),
        ],
    )
    @test IS.validate_document(doc) === nothing
end

@testset "outputs: overlapping rows on two subset axes are rejected" begin
    data = IS.SystemData()
    for name in ("c1", "c2", "c3", "c4")
        IS.add_component!(data, Compressor(name))
    end
    a = _compressor_axis(2, "a")
    b = _compressor_axis(2, "b")
    doc = _rule_doc(
        IS.OutputAxis[a, b],
        [_rule_dataset("A__a", "A", a), _rule_dataset("A__b", "A", b)],
    )
    @test IS.validate_document(doc) === nothing
    overlapping = Dict{Tuple{String, String}, IS.AbstractAxisData}(
        ("model", "Compressor__a") => _named_axis_data(Compressor, data, ["c1", "c2"]),
        ("model", "Compressor__b") => _named_axis_data(Compressor, data, ["c2", "c3"]),
    )
    dir = mktempdir()
    @test_throws ArgumentError IS.open_outputs_writer(dir, doc; axis_data = overlapping)
    @test_throws r"model model: datasets A__a and A__b of entry type A .*share a row: axis Compressor__a row 2 and axis Compressor__b row 1: ids \[2\], labels \[\"c2\"\]" IS.open_outputs_writer(
        dir, doc; axis_data = overlapping)
    @test !isfile(joinpath(dir, "outputs.json"))
    disjoint = copy(overlapping)
    disjoint[("model", "Compressor__b")] = _named_axis_data(Compressor, data, ["c3", "c4"])
    reader = _rule_reader(doc, disjoint)
    @test IS.validate_components(reader, "model", data) === nothing
    # validate_components reads the rows from the file
    HDF5.h5open(joinpath(IS.get_directory(reader), "outputs.h5"), "r+") do f
        g = f["/model/axes/Compressor__b"]
        HDF5.delete_object(g, "ids")
        HDF5.delete_object(g, "labels")
        g["ids"] = Int64[2 3]
        g["labels"] = ["c2" "c3"]
    end
    @test_throws r"datasets A__a and A__b .*axis Compressor__a row 2 and axis Compressor__b row 1: ids \[2\]" IS.validate_components(
        reader, "model", data)

    # with two component positions, the axes must share a row at both
    for name in ("p1", "p2")
        IS.add_component!(data, Pipe(name))
    end
    x = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 1, "x")
    y = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 1, "y")
    port = IS.LabelAxis("port", ["in", "out"])
    doc = _rule_doc(
        IS.OutputAxis[a, b, x, y, port],
        [
            _rule_dataset("A__a_x", "A", a, port, x),
            _rule_dataset("A__b_y", "A", b, port, y),
        ],
    )
    two = copy(overlapping)
    two[("model", "Pipe__x")] = _named_axis_data(Pipe, data, ["p1"])
    two[("model", "Pipe__y")] = _named_axis_data(Pipe, data, ["p2"])
    @test IS.validate_components(_rule_reader(doc, two), "model", data) === nothing
    p1 = IS.get_id(IS.get_component(Pipe, data, "p1"))
    two[("model", "Pipe__y")] = _named_axis_data(Pipe, data, ["p1"])
    @test_throws Regex(
        "datasets A__a_x and A__b_y .*axis Compressor__a row 2 and axis Compressor__b row 1: ids \\[2\\].*; axis Pipe__x row 1 and axis Pipe__y row 1: ids \\[$p1\\], labels \\[\"p1\"\\]",
    ) IS.open_outputs_writer(mktempdir(), doc; axis_data = two)

    # three datasets hold compressor c2; only the second and third also share a pipe
    c = _compressor_axis(2, "c")
    z = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 1, "z")
    doc = _rule_doc(
        IS.OutputAxis[a, b, c, x, y, z, port],
        [
            _rule_dataset("A__a_x", "A", a, port, x),
            _rule_dataset("A__b_y", "A", b, port, y),
            _rule_dataset("A__c_z", "A", c, port, z),
        ],
    )
    three = copy(overlapping)
    three[("model", "Compressor__c")] = _named_axis_data(Compressor, data, ["c4", "c2"])
    three[("model", "Pipe__x")] = _named_axis_data(Pipe, data, ["p1"])
    three[("model", "Pipe__y")] = _named_axis_data(Pipe, data, ["p2"])
    three[("model", "Pipe__z")] = _named_axis_data(Pipe, data, ["p2"])
    @test_throws r"datasets A__b_y and A__c_z .*axis Compressor__b row 1 and axis Compressor__c row 2: ids \[2\]" IS.open_outputs_writer(
        mktempdir(), doc; axis_data = three)
end

@testset "outputs: shared aggregate rows are rejected" begin
    data = IS.SystemData()
    for i in 1:13
        IS.add_component!(data, Pipe("p$i"))
    end
    x = IS.AggregateAxis("pipe_groups", 1, "x")
    y = IS.AggregateAxis("pipe_groups", 2, "y")
    doc = _rule_doc(
        IS.OutputAxis[x, y],
        [_rule_dataset("A__x", "A", x), _rule_dataset("A__y", "A", y)],
    )
    @test IS.validate_document(doc) === nothing
    pipes(n) = fill("Pipe", n)
    groups = Dict{Tuple{String, String}, IS.AbstractAxisData}(
        ("model", "pipe_groups__x") =>
            IS.AggregateAxisData(["g1"], [Int64[11, 12]], [pipes(2)]),
        ("model", "pipe_groups__y") =>
            IS.AggregateAxisData(
                ["h1", "h2"],
                [Int64[13], Int64[12, 11]],
                [pipes(1), pipes(2)],
            ),
    )
    @test_throws ArgumentError IS.open_outputs_writer(mktempdir(), doc; axis_data = groups)
    @test_throws r"model model: datasets A__x and A__y of entry type A .*share a row: axis pipe_groups__x row 1 \(g1\) and axis pipe_groups__y row 2 \(h2\): member ids \[11, 12\]" IS.open_outputs_writer(
        mktempdir(), doc; axis_data = groups)
    # member sets that overlap without being equal are different rows
    groups[("model", "pipe_groups__y")] =
        IS.AggregateAxisData(["h1", "h2"], [Int64[11], Int64[12, 13]], [pipes(1), pipes(2)])
    @test IS.validate_components(_rule_reader(doc, groups), "model", data) === nothing
end

@testset "outputs: rows shared at the last entity position only are accepted" begin
    data = IS.SystemData()
    for name in ("c1", "c2", "c3", "c4")
        IS.add_component!(data, Compressor(name))
    end
    IS.add_component!(data, Pipe("p1"))
    a = _compressor_axis(2, "a")
    b = _compressor_axis(2, "b")
    x = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 1, "x")
    y = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 1, "y")
    doc = _rule_doc(
        IS.OutputAxis[a, b, x, y],
        [_rule_dataset("A__a_x", "A", a, x), _rule_dataset("A__b_y", "A", b, y)],
    )
    axis_data = Dict{Tuple{String, String}, IS.AbstractAxisData}(
        ("model", "Compressor__a") => _named_axis_data(Compressor, data, ["c1", "c2"]),
        ("model", "Compressor__b") => _named_axis_data(Compressor, data, ["c3", "c4"]),
        ("model", "Pipe__x") => _named_axis_data(Pipe, data, ["p1"]),
        ("model", "Pipe__y") => _named_axis_data(Pipe, data, ["p1"]),
    )
    @test IS.validate_components(_rule_reader(doc, axis_data), "model", data) === nothing
end

@testset "outputs: an aggregate row names each member once" begin
    @test_throws r"row 2 \(label b\) repeats member id 3" IS.AggregateAxisData(
        ["a", "b"], [[1, 2], [3, 4, 3]], [["Pipe", "Pipe"], ["Pipe", "Pipe", "Pipe"]])
    @test_throws r"row 1 \(label a\) repeats member id 1" IS.AggregateAxisData(
        ["a"], Int64[1, 1], Int64[0, 2], ["Pipe", "Pipe"])
    # two rows may hold the same member
    shared = IS.AggregateAxisData(["a", "b"], [[1, 2], [2]], [["Pipe", "Pipe"], ["Pipe"]])
    @test shared.member_offsets == [0, 2, 3]
end

@testset "outputs: the writer rejects an axis that holds one row twice" begin
    # pipes take ids 1 to 3, the compressor takes id 4
    columns = [IS.ComponentAxisColumn("Pipe"), IS.ComponentAxisColumn("Compressor")]
    axis = IS.ComponentAxis(columns, 3)
    repeated = IS.AxisData(Int64[1 2 1; 4 4 4], ["p1" "p2" "p1"; "c1" "c1" "c1"])
    doc, kwargs = _one_model_writer_args(axis, repeated)
    dir = mktempdir()
    @test_throws r"model model: axis \"Pipe__Compressor\" rows 1 and 3 have the same ids \[1, 4\], labels \[\"p1\", \"c1\"\] and \[\"p1\", \"c1\"\]" IS.write_outputs(
        dir, doc; kwargs...)
    @test !isfile(joinpath(dir, "outputs.json"))
    # an aggregate row is the set of its members
    groups = IS.AggregateAxisData(
        ["g1", "g2", "g3"],
        [[1, 4], [2], [4, 1]],
        [["Pipe", "Compressor"], ["Pipe"], ["Compressor", "Pipe"]],
    )
    doc, kwargs = _one_model_writer_args(IS.AggregateAxis("pipe_groups", 3), groups)
    @test_throws r"model model: axis \"pipe_groups\" rows 1 \(g1\) and 3 \(g3\) have the same member ids \[1, 4\]" IS.write_outputs(
        mktempdir(), doc; kwargs...)
end

# Replace HDF5 datasets of the axis `name` in the artifact of `reader`, whose model is `model`.
function _rewrite_axis!(reader, name; datasets...)
    HDF5.h5open(joinpath(IS.get_directory(reader), "outputs.h5"), "r+") do f
        g = f["/model/axes/$name"]
        for (key, value) in datasets
            HDF5.delete_object(g, string(key))
            g[string(key)] = value
        end
    end
    return
end

@testset "outputs: validate_components rejects a stored axis that holds one row twice" begin
    data = _aggregate_system()
    reader = _aggregate_reader(
        IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 3),
        _named_axis_data(Pipe, data, ["p1", "p2", "p3"]),
    )
    @test IS.validate_components(reader, "model", data) === nothing
    _rewrite_axis!(reader, "Pipe"; ids = Int64[1 2 1], labels = ["p1" "p2" "p1"])
    @test_throws r"model model: axis \"Pipe\" rows 1 and 3 have the same ids \[1\]" IS.validate_components(
        reader, "model", data)

    reader = _aggregate_reader(IS.AggregateAxis("pipe_groups", 2), _aggregate_data(data))
    @test IS.validate_components(reader, "model", data) === nothing
    _rewrite_axis!(
        reader,
        "pipe_groups";
        member_ids = Int64[1, 4, 4, 1],
        member_offsets = Int64[0, 2, 4],
        member_types = ["Pipe", "Compressor", "Compressor", "Pipe"],
    )
    @test_throws r"model model: axis \"pipe_groups\" rows 1 \(p1_c1_twin\) and 2 \(p2\) have the same member ids \[1, 4\]" IS.validate_components(
        reader, "model", data)
    # a stored row that names one member twice
    _rewrite_axis!(
        reader,
        "pipe_groups";
        member_ids = Int64[1, 1, 2],
        member_offsets = Int64[0, 2, 3],
        member_types = ["Pipe", "Pipe", "Pipe"],
    )
    @test_throws r"model model: axis pipe_groups: row 1 \(label p1_c1_twin\) repeats member id 1" IS.validate_components(
        reader, "model", data)
end

@testset "outputs: aggregate labels are not empty and differ between rows" begin
    @test_throws ArgumentError IS.AggregateAxisData(
        ["g", "h", "g"], [[1], [2], [3]], [["Pipe"], ["Pipe"], ["Pipe"]])
    @test_throws r"rows 1 and 3 have the same label \"g\"" IS.AggregateAxisData(
        ["g", "h", "g"], [[1], [2], [3]], [["Pipe"], ["Pipe"], ["Pipe"]])
    @test_throws r"row 2 has an empty label" IS.AggregateAxisData(
        ["g", ""], [[1], [2]], [["Pipe"], ["Pipe"]])
    @test_throws r"row 1 has an empty label" IS.AggregateAxisData(
        [""], Int64[1], Int64[0, 1], ["Pipe"])
    # the reader names the model and the axis of stored labels that break the rule
    data = _aggregate_system()
    reader = _aggregate_reader(IS.AggregateAxis("pipe_groups", 2), _aggregate_data(data))
    _rewrite_axis!(reader, "pipe_groups"; labels = ["p2", "p2"])
    @test_throws r"model model: axis pipe_groups: rows 1 and 2 have the same label \"p2\"" IS.read_axis_data(
        reader, "model", "pipe_groups")
    @test_throws ArgumentError IS.validate_components(reader, "model", data)
end

@testset "outputs: the writer checks aggregate axis data changed after construction" begin
    data = _aggregate_system()
    axis = IS.AggregateAxis("pipe_groups", 2)
    # a row view written through, so the row names one member twice
    repeated = _aggregate_data(data)
    row = IS.get_member_ids(repeated, 1)
    row[2] = row[1]
    doc, kwargs = _one_model_writer_args(axis, repeated)
    dir = joinpath(mktempdir(), "out")
    @test_throws r"model model: axis \"pipe_groups\": row 1 \(label p1_c1_twin\) repeats member id 1" IS.write_outputs(
        dir, doc; kwargs...)
    @test !ispath(dir)
    # offsets that the caller changed after construction, so row 2 has no members
    offsets = Int64[0, 2, 3]
    emptied = IS.AggregateAxisData(
        ["p1_c1_twin", "p2"], Int64[1, 4, 2], offsets, ["Pipe", "Compressor", "Pipe"])
    offsets[2] = 3
    doc, kwargs = _one_model_writer_args(axis, emptied)
    @test_throws r"model model: axis \"pipe_groups\": member offsets must be strictly increasing: row 2 \(label p2\)" IS.write_outputs(
        dir, doc; kwargs...)
    @test !ispath(dir)
    # a label that the caller changed after construction to the label of another row
    relabeled = _aggregate_data(data)
    IS.get_labels(relabeled)[2] = "p1_c1_twin"
    doc, kwargs = _one_model_writer_args(axis, relabeled)
    @test_throws r"model model: axis \"pipe_groups\": rows 1 and 2 have the same label \"p1_c1_twin\"" IS.write_outputs(
        dir, doc; kwargs...)
    @test !ispath(dir)
end

# Bytes that the row constructor of `AggregateAxisData` allocates after a warm-up call.
function _aggregate_constructor_bytes(labels, members, types)
    IS.AggregateAxisData(labels, members, types)
    return @allocated IS.AggregateAxisData(labels, members, types)
end

@testset "outputs: the row constructor of AggregateAxisData allocates once per vector" begin
    n = 5_000
    labels = ["g$i" for i in 1:n]
    members = [Int64[2i - 1, 2i] for i in 1:n]
    types = [["Pipe", "Compressor"] for _ in 1:n]
    @test _aggregate_constructor_bytes(labels, members, types) < 1_000_000
    d = IS.AggregateAxisData(labels, members, types)
    @test collect(IS.get_member_ids(d, n)) == [2n - 1, 2n]
    @test collect(IS.get_member_types(d, n)) == ["Pipe", "Compressor"]
end
