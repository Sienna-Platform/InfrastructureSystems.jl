# Tests the part status arrays of the outputs writer and the strict reads.

@testset "outputs status: open_outputs_writer creates every status array UNWRITTEN" begin
    m = _single_meta()
    w = _open_single(mktempdir(), m)
    for d in IS.get_datasets(outputs_model(m, "model"))
        @test _stored_status(w, "model", IS.get_name(d)) == fill(_UNWRITTEN, 7)
    end
    @test _stored_table_status(w, "model", "optimizer_stats") == fill(_UNWRITTEN, 7)
    IS.abort!(w)
    w = _open_emulator(mktempdir(), _emulator_doc(; static = true))
    @test _stored_status(w, "Emulate", "FlowVariable__Pipe") == fill(_UNWRITTEN, 12)
    @test _stored_status(w, "Emulate", "Static__Pipe") == [_UNWRITTEN]
    IS.abort!(w)
end

@testset "outputs status: flush writes the status of each write" begin
    m = _single_meta()
    w = _open_single(mktempdir(), m)
    IS.write_execution!(w, "model", _NAME, fill(2.0, 48, 76), 2)
    @test _stored_status(w, "model", _NAME) == fill(_UNWRITTEN, 7)
    @test isnothing(flush(w))
    @test _stored_status(w, "model", _NAME) ==
          [_UNWRITTEN, _WRITTEN, _UNWRITTEN, _UNWRITTEN, _UNWRITTEN, _UNWRITTEN, _UNWRITTEN]
    IS.write_table!(
        w,
        "model",
        "optimizer_stats",
        _all_tables(m)[("model", "optimizer_stats")],
    )
    flush(w)
    @test _stored_table_status(w, "model", "optimizer_stats") == fill(_WRITTEN, 7)
    IS.abort!(w)
    @test_throws "is not running" flush(w)
end

@testset "outputs status: strict reads refuse positions that are not WRITTEN" begin
    m = _single_meta()
    dir = mktempdir()
    w = _open_single(dir, m)
    for e in (1, 2, 4, 5, 6, 7)
        _write_single_execution!(w, m, e)
    end
    _bundles!(m, dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, "model", _NAME) ==
          [_WRITTEN, _WRITTEN, _UNWRITTEN, _WRITTEN, _WRITTEN, _WRITTEN, _WRITTEN]
    @test_throws "model model: dataset FlowVariable__Compressor: positions 3 (UNWRITTEN) are not WRITTEN; read with require_written = false" IS.read_dataset(
        r,
        "model",
        _NAME,
    )
    @test IS.read_dataset(r, "model", _NAME; execution = 2)[1] == fill(2.0, 48, 76)
    values, names = IS.read_dataset(Float64, r, "model", _NAME; require_written = false)
    @test all(isnan, values[:, :, 3])
    @test values[:, :, 4] == fill(4.0, 48, 76)
    @test IS.read_table_status(r, "model", "optimizer_stats") == fill(_UNWRITTEN, 7)
    @test_throws "model model: table optimizer_stats: rows 1 (UNWRITTEN), 2 (UNWRITTEN), 3 (UNWRITTEN), 4 (UNWRITTEN), 5 (UNWRITTEN) and 2 more are not WRITTEN" IS.read_table(
        r,
        "model",
        "optimizer_stats",
    )
    @test all(
        c -> length(c) == 7,
        IS.read_table(r, "model", "optimizer_stats"; require_written = false),
    )
end

@testset "outputs status: an artifact without a status array is not read" begin
    dir = _written_single_dir()
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        HDF5.delete_object(f, "/model/status/datasets/FlowVariable__Compressor")
    end
    @test_throws "has no status array /model/status/datasets/FlowVariable__Compressor; outputs files without status arrays are not read" IS.open_outputs_reader(
        dir,
    )
end

@testset "outputs status: a code outside PartStatus names its position" begin
    dir = _written_single_dir()
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        f["/model/status/datasets/FlowVariable__Compressor"][1:1] = UInt8[7]
    end
    r = IS.open_outputs_reader(dir)
    @test_throws "model model: dataset FlowVariable__Compressor: status code 7 at position 1 is not a PartStatus code" IS.read_part_status(
        r,
        "model",
        _NAME,
    )
end

@testset "outputs status: PartStatus codes match the outputs schema" begin
    schema = JSON.parsefile(
        joinpath(pkgdir(InfrastructureOutputSchemas), "src", "schemas", "common.json"),
    )
    @test schema["\$defs"]["PartStatus"]["enum"] == [0, 1, 2]
    @test [Int(s) for s in instances(IS.PartStatus.Value)] == [0, 1, 2]
    @test [string(s) for s in instances(IS.PartStatus.Value)] ==
          ["UNWRITTEN", "WRITTEN", "SKIPPED"]
end

@testset "outputs status: unwritten string rows read as empty strings" begin
    m = _with_extras(_single_meta())
    dir = mktempdir()
    w = _open_single(dir, m)
    _bundles!(m, dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_table(r, "model", "notes"; require_written = false).note == ["", "", ""]
end

@testset "outputs status: datasets with a time axis and without a status axis" begin
    dir = mktempdir()
    doc = _emulator_doc(; static = true)
    w = _open_emulator(dir, doc)
    _bundles!(doc, dir)
    IS.write_values!(w, "Emulate", "FlowVariable__Pipe", _row_values(1:12))
    IS.write_table!(w, "Emulate", "optimizer_stats",
        _table_rows(doc, "Emulate", "optimizer_stats", 1:12))
    @test_throws "model Emulate: dataset Static__Pipe was never written" IS.finalize!(
        w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, "Emulate", "FlowVariable__Pipe") == fill(_WRITTEN, 12)
    @test IS.read_dataset(r, "Emulate", "FlowVariable__Pipe")[1] == _row_values(1:12)
    @test IS.read_part_status(r, "Emulate", "Static__Pipe") == [_UNWRITTEN]
    @test_throws "dataset Static__Pipe: positions 1 (UNWRITTEN) are not WRITTEN" IS.read_dataset(
        r, "Emulate", "Static__Pipe")
end
