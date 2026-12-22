# Tests `src/outputs/reader.jl`. Reuses helpers from test_outputs_writer.jl.

function _written_single_dir(vals = rand(48, 76, 7))
    m = _single_meta()
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = simulation_axis_data(m),
        systems = _bundle_systems(m),
        values = Dict(("model", _NAME) => vals,
            ("model", "RunVariable__Compressor") => rand(48, 76, 7),
            ("model", "CompressorReserveVariable__CompressorReserve__Reserve_Up") =>
                rand(48, 152, 7),
            ("model", "CompressionCostExpression__Compressor") => rand(48, 76, 7)),
        tables = Dict(
            ("model", "optimizer_stats") => (
                execution = collect(Int64, 1:7), objective_value = rand(7),
                termination_status = ones(Int64, 7), solve_time = rand(7)),
        ))
    return dir
end

@testset "outputs reader: read back what the writer wrote" begin
    m = _single_meta()
    vals = rand(48, 76, 7)
    dir = _written_single_dir(vals)
    a = IS.open_outputs_reader(dir)
    @test IS.get_directory(a) == dir
    model = only(IS.get_models(IS.get_document(a)))
    @test sort!([IS.axis_name(x) for x in IS.get_axes(model)]) ==
          ["Compressor", "CompressorReserve__Compressor", "execution", "horizon"]
    @test IS.get_status(IS.get_document(a)) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    @test IS.list_models(a) == ["model"]
    @test _NAME in IS.list_datasets(a, "model")
    @test IS.list_tables(a, "model") == ["optimizer_stats"]
    arr, axes = IS.read_dataset(a, "model", _NAME)
    @test arr == vals
    @test axes == ["horizon", "Compressor", "execution"]
    part, paxes = IS.read_dataset(a, "model", _NAME; execution = 2:3)
    @test part == vals[:, :, 2:3]
    @test paxes == axes
    one, oaxes = IS.read_dataset(a, "model", _NAME; execution = 4)
    @test one == vals[:, :, 4]
    @test oaxes == ["horizon", "Compressor"]
    @test_throws ArgumentError IS.read_dataset(a, "model", _NAME; execution = 8)
    ad = IS.read_axis_data(a, "model", "Compressor")
    @test size(IS.get_labels(ad)) == (1, 76)
    @test size(IS.get_ids(ad)) == (1, 76)
    ex = IS.read_axis_data(a, "model", "execution")
    @test IS.get_timestamps(ex) ==
          IS.axis_timestamps(outputs_axis(IS.get_models(m)[1], "execution"))
    @test typeof(IS.get_axis(a, "model", "horizon")) === IS.HorizonAxis
    @test isempty(IS.get_timestamps(IS.read_axis_data(a, "model", "horizon")))
    tbl = IS.read_table(a, "model", "optimizer_stats")
    @test tbl.execution == 1:7
    @test length(tbl.objective_value) == 7
end

@testset "outputs: write and read a dataset by name" begin
    m = _single_meta()
    dir = mktempdir()
    vals = rand(48, 76, 7)
    IS.write_outputs(dir, m; axis_data = simulation_axis_data(m),
        values = merge(_all_values(m), Dict(("model", "FlowVariable__Compressor") => vals)),
        tables = _all_tables(m), systems = _bundle_systems(m))
    reader = IS.open_outputs_reader(dir)
    arr, axis_names = IS.read_dataset(reader, "model", "FlowVariable__Compressor")
    @test arr == vals
    @test axis_names == ["horizon", "Compressor", "execution"]
    one, one_axes =
        IS.read_dataset(Float64, reader, "model", "FlowVariable__Compressor"; execution = 2)
    @test one == vals[:, :, 2]
    @test one_axes == ["horizon", "Compressor"]
    @test IS.list_datasets(reader, "model") == [
        "FlowVariable__Compressor",
        "RunVariable__Compressor",
        "CompressorReserveVariable__CompressorReserve__Reserve_Up",
        "CompressionCostExpression__Compressor",
    ]
    @test_throws r"model model: no dataset FlowVariable" IS.read_dataset(
        reader, "model", "FlowVariable")
end

@testset "outputs reader: get_model gives the model by name" begin
    dir = _written_single_dir()
    a = IS.open_outputs_reader(dir)
    @test IS.get_name(IS.get_model(a, "model")) == "model"
    @test_throws "model nope is not in the artifact at $dir" IS.get_model(a, "nope")
end

@testset "outputs reader: get_dataset and has_dataset find the dataset by its name" begin
    model = IS.get_model(IS.open_outputs_reader(_written_single_dir()), "model")
    name = "CompressorReserveVariable__CompressorReserve__Reserve_Up"
    @test IS.has_dataset(model, name)
    @test IS.get_entry_type(IS.get_dataset(model, name)) == "CompressorReserveVariable"
    @test !IS.has_dataset(model, "CompressorReserveVariable")
    @test_throws ArgumentError IS.get_dataset(model, "CompressorReserveVariable")
    @test_throws "model model: no dataset CompressorReserveVariable" IS.get_dataset(
        model, "CompressorReserveVariable")
end

@testset "outputs reader: get_dataset_axes gives the axes in storage order" begin
    a = IS.open_outputs_reader(_written_single_dir())
    model = IS.get_model(a, "model")
    d = IS.get_dataset(model, _NAME)
    axes = IS.get_dataset_axes(model, d)
    @test axes == [IS.get_axis(a, "model", n) for n in IS.get_axis_names(d)]
    _, names = IS.read_dataset(a, "model", _NAME)
    @test reverse(IS.axis_name.(axes)) == names
end

@testset "outputs reader: missing things" begin
    a = IS.open_outputs_reader(_written_single_dir())
    @test_throws ArgumentError IS.read_dataset(a, "model", "Nope")
    @test_throws r"model.*Nope" IS.read_dataset(a, "model", "Nope")
    @test_throws ArgumentError IS.read_dataset(a, "ZZ", _NAME)
    @test_throws ArgumentError IS.read_table(a, "model", "nope")
    @test_throws ArgumentError IS.get_axis(a, "model", "nope")
    @test_throws ArgumentError IS.list_datasets(a, "ZZ")
end

@testset "outputs reader: open_outputs_reader validates the directory" begin
    dir = mktempdir()
    cp(_SINGLE_JSON, joinpath(dir, "outputs.json"))
    @test_throws ArgumentError IS.open_outputs_reader(dir)
    @test_throws ArgumentError IS.open_outputs_reader(mktempdir())
end

function _with_extras(m::IS.OutputsDocument)
    e = outputs_model(m, "model")
    ds = IS.OutputDataset(
        "CompressorStatus__Compressor",
        "CompressorStatus",
        Dict{String, String}(),
        Dict{String, IS.AnnotationValue}("container" => "variables"),
        ["execution", "Compressor", "horizon"],
        "bool",
        false,
        "Dimensionless",
        IS.NaturalUnit(),
        "1",
        [1, 76, 48],
        String[],
        "execution",
    )
    tbl = IS.OutputTable(
        "notes",
        3,
        [IS.OutputColumn("execution", "i64"), IS.OutputColumn("note", "str")],
    )
    e2 = _with(e; datasets = vcat(IS.get_datasets(e), ds), tables = vcat(e.tables, tbl))
    return _with(m; models = [e2])
end

@testset "outputs reader: bool dataset and str table column round trip" begin
    m = _with_extras(_single_meta())
    dir = mktempdir()
    flags = rand(Bool, 48, 76, 7)
    notes = ["a", "bb", "ccc"]
    IS.write_outputs(dir, m; axis_data = simulation_axis_data(m),
        systems = _bundle_systems(m),
        values = merge(_all_values(m),
            Dict(("model", "CompressorStatus__Compressor") => flags)),
        tables = merge(_all_tables(m),
            Dict(("model", "notes") => (execution = Int64[1, 2, 3], note = notes))))
    a = IS.open_outputs_reader(dir)
    arr, _ = IS.read_dataset(a, "model", "CompressorStatus__Compressor")
    @test eltype(arr) == Bool
    @test arr == flags
    t = IS.read_table(a, "model", "notes")
    @test eltype(t.note) == String
    @test t.note == notes
    @test t.execution == [1, 2, 3]
end

@testset "outputs reader: OutputsReader is a plain struct" begin
    @test !(IS.OutputsReader <: IS.Outputs)
    @test supertype(IS.OutputsReader) === Any
end

@testset "outputs reader: RUNNING status warns" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    for name in values(IS.get_systems(m))
        mkpath(joinpath(dir, name))
    end
    flush(w)
    @test_logs (:warn, r"status RUNNING") IS.open_outputs_reader(dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    @test_logs IS.open_outputs_reader(dir)
end

@testset "outputs reader: a missing system bundle directory is an error" begin
    dir = _written_single_dir()
    uuid, name =
        first(IS.get_systems(IS.read_outputs_document(joinpath(dir, "outputs.json"))))
    rm(joinpath(dir, name); recursive = true)
    @test_throws ArgumentError IS.open_outputs_reader(dir)
    @test_throws "bundle directory \"$name\"" IS.open_outputs_reader(dir)
end

@testset "outputs reader: stored shape and dtype must match the document" begin
    dir = _written_single_dir()
    a = IS.open_outputs_reader(dir)
    path = "/model/datasets/RunVariable__Compressor"
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        HDF5.delete_object(f, path)
        f[path] = rand(48, 75, 7)
    end
    @test_throws ArgumentError IS.read_dataset(a, "model", "RunVariable__Compressor")
    @test_throws "dataset RunVariable__Compressor is stored with size (48, 75, 7)" IS.read_dataset(
        a, "model", "RunVariable__Compressor")
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        HDF5.delete_object(f, path)
        f[path] = rand(Float32, 48, 76, 7)
    end
    @test_throws "stored as Float32" IS.read_dataset(
        a, "model", "RunVariable__Compressor")
    # the other datasets still read
    arr, _ = IS.read_dataset(a, "model", _NAME)
    @test size(arr) == (48, 76, 7)
end

function _written_attachment_dir()
    m = _single_meta_with_attachment()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    _write_all_but_attachments!(w, m, dir)
    IS.write_attachment!(_write_marker!, w, "model", "factors")
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    return dir
end

_read_marker(g::HDF5.Group) = read(g["marker"])
_group_name(g::HDF5.Group) = HDF5.name(g)

function _write_into(g::HDF5.Group)
    g["other"] = 1
    return
end

@testset "outputs reader: open_attachment gives the attachment group" begin
    a = IS.open_outputs_reader(_written_attachment_dir())
    model = IS.get_model(a, "model")
    @test IS.get_attachments(model) == [_ATTACHMENT]
    @test IS.open_attachment(_read_marker, a, "model", "factors") == Int64[1, 2, 3]
    @test IS.open_attachment(_group_name, a, "model", "factors") ==
          "/model/attachments/factors"
    @test_throws HDF5.API.H5Error IS.open_attachment(_write_into, a, "model", "factors")
    # The datasets still read the same with an attachment present.
    @test size(first(IS.read_dataset(a, "model", _NAME))) ==
          (48, 76, 7)
end

@testset "outputs reader: open_attachment errors" begin
    dir = _written_attachment_dir()
    a = IS.open_outputs_reader(dir)
    @test_throws "model model: no attachment nope" IS.open_attachment(
        _read_marker, a, "model", "nope")
    @test_throws "unknown model nope" IS.open_attachment(_read_marker, a, "nope", "factors")
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        HDF5.delete_object(f, "/model/attachments/factors")
    end
    @test_throws "model model: attachment factors has no HDF5 group /model/attachments/factors" IS.open_attachment(
        _read_marker, a, "model", "factors")
end
