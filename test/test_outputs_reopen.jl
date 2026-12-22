# Tests close and reopen_outputs_writer.

@testset "outputs reopen: close, reopen, then finalize" begin
    m = _single_meta()
    dir = mktempdir()
    w = _open_single(dir, m)
    for e in 1:3
        _write_single_execution!(w, m, e)
    end
    IS.write_table_rows!(
        w,
        "model",
        "optimizer_stats",
        _table_rows(m, "model", "optimizer_stats", 1:3),
        1:3,
    )
    @test isnothing(close(w))
    @test isnothing(close(w))
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.RUNNING
    @test_throws "outputs writer for $dir is not running" IS.write_execution!(
        w,
        "model",
        _NAME,
        zeros(48, 76),
        4,
    )
    w2 = IS.reopen_outputs_writer(dir)
    for e in 4:7
        _write_single_execution!(w2, m, e)
    end
    IS.write_table_rows!(
        w2,
        "model",
        "optimizer_stats",
        _table_rows(m, "model", "optimizer_stats", 4:7),
        4:7,
    )
    _bundles!(m, dir)
    IS.finalize!(w2; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, "model", _NAME) == fill(_WRITTEN, 7)
    @test IS.read_dataset(r, "model", _NAME; execution = 2)[1] == fill(2.0, 48, 76)
    @test IS.read_dataset(r, "model", _NAME; execution = 6)[1] == fill(6.0, 48, 76)
end

@testset "outputs reopen: rows continue after a close in the middle of a chunk" begin
    dir = mktempdir()
    doc = _emulator_doc()
    w = _open_emulator(dir, doc)
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(1:2), 1:2)
    close(w)
    w2 = IS.reopen_outputs_writer(dir)
    @test_throws "rows 2:2 are not after the rows already written or skipped (next free row 3)" IS.write_rows!(
        w2,
        "Emulate",
        "FlowVariable__Pipe",
        _row_values(2:2),
        2:2,
    )
    IS.write_rows!(w2, "Emulate", "FlowVariable__Pipe", _row_values(3:12), 3:12)
    IS.write_table!(w2, "Emulate", "optimizer_stats", (solve_time = collect(1.0:12.0),))
    _bundles!(doc, dir)
    IS.finalize!(w2; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, "Emulate", "FlowVariable__Pipe") == fill(_WRITTEN, 12)
    @test IS.read_dataset(r, "Emulate", "FlowVariable__Pipe")[1] == _row_values(1:12)
end

@testset "outputs reopen: only a RUNNING artifact with its status arrays reopens" begin
    dir = mktempdir()
    w = _open_emulator(dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    @test_throws "artifact $dir has status FAILED; reopen_outputs_writer takes a RUNNING artifact only" IS.reopen_outputs_writer(
        dir,
    )
    dir = mktempdir()
    close(_open_emulator(dir))
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
        HDF5.delete_object(f, "/Emulate/status/datasets/FlowVariable__Pipe")
    end
    @test_throws "has no status array /Emulate/status/datasets/FlowVariable__Pipe" IS.reopen_outputs_writer(
        dir,
    )
    dir = mktempdir()
    close(_open_emulator(dir))
    @test_throws "rejected" IS.reopen_outputs_writer(dir; check = _ -> error("rejected"))
end

@testset "outputs reopen: a closed writer finalizes FAILED but not SUCCESSFULLY_FINALIZED" begin
    dir = mktempdir()
    w = _open_emulator(dir)
    close(w)
    @test_throws "outputs writer for $dir is closed; reopen it with reopen_outputs_writer before finalize! with SUCCESSFULLY_FINALIZED" IS.finalize!(
        w;
        status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED,
    )
    IS.abort!(w)
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.FAILED
end

@testset "outputs reopen: an attachment written before close counts as written" begin
    m = _single_meta_with_attachment()
    dir = mktempdir()
    w = _open_single(dir, m)
    @test_throws "attachment producer failed" IS.write_attachment!(
        g -> error("attachment producer failed"), w, "model", "factors")
    @test !haskey(w.file, "/model/attachments/factors")
    IS.write_attachment!(_write_marker!, w, "model", "factors")
    close(w)
    w2 = IS.reopen_outputs_writer(dir)
    @test_throws "already written" IS.write_attachment!(
        _write_marker!,
        w2,
        "model",
        "factors",
    )
    _write_all_but_attachments!(w2, m, dir)
    IS.finalize!(w2; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
end

@testset "outputs reopen: skipped parts stay skipped" begin
    dir = mktempdir()
    m = _single_meta()
    w = _open_single(dir, m)
    IS.mark_skipped!(w, "model", 2:2)
    close(w)
    w2 = IS.reopen_outputs_writer(dir)
    @test_throws "execution 2 is SKIPPED" IS.write_execution!(
        w2,
        "model",
        _NAME,
        zeros(48, 76),
        2,
    )
    IS.abort!(w2)
    dir = mktempdir()
    w = _open_emulator(dir)
    IS.mark_skipped!(w, "Emulate", 1:6)
    close(w)
    w2 = IS.reopen_outputs_writer(dir)
    @test_throws "(next free row 7)" IS.write_rows!(
        w2,
        "Emulate",
        "FlowVariable__Pipe",
        _row_values(6:6),
        6:6,
    )
    IS.abort!(w2)
end

@testset "outputs reopen: a status array that does not fit the document is refused" begin
    path = "/Emulate/status/tables/optimizer_stats"
    for (codes, message) in (
        (zeros(UInt8, 11), "status array has length 11, the document expects 12"),
        (zeros(Int64, 12), "status array is stored as Int64, expected UInt8"),
        (fill(0x09, 12), "status code 9 at position 1 is not a PartStatus code"),
    )
        dir = mktempdir()
        close(_open_emulator(dir))
        HDF5.h5open(joinpath(dir, "outputs.h5"), "r+") do f
            HDF5.delete_object(f, path)
            f[path] = codes
        end
        @test_throws message IS.reopen_outputs_writer(dir)
    end
end
