# A writer killed after a flush leaves the flushed executions readable and the rest UNWRITTEN.

@testset "outputs kill: flushed executions survive a killed writer" begin
    n = 3
    dir = mktempdir()
    child = joinpath(@__DIR__, "outputs_kill_child.jl")
    separator = ":"
    if Sys.iswindows()
        separator = ";"
    end
    cmd = addenv(
        `$(Base.julia_cmd()) --startup-file=no --project=$(dirname(Base.active_project())) $child $dir $n`,
        "JULIA_DEPOT_PATH" => join(DEPOT_PATH, separator),
        "JULIA_LOAD_PATH" => join(["@", "@stdlib"], separator),
    )
    proc = open(cmd, "r+")
    watchdog = Timer(_ -> kill(proc, Base.SIGKILL), 600)
    @test readline(proc) == "READY"
    kill(proc, Base.SIGKILL)
    wait(proc)
    close(watchdog)
    @test !success(proc)
    reader =
        @test_logs (:warn, r"status RUNNING") match_mode = :any IS.open_outputs_reader(dir)
    @test IS.get_status(IS.get_document(reader)) == IS.Simulation.RunStatus.RUNNING
    @test IS.read_part_status(reader, "model", "FlowVariable__Pipe") ==
          [fill(_WRITTEN, n); fill(_UNWRITTEN, 2)]
    for i in 1:n
        @test IS.read_dataset(reader, "model", "FlowVariable__Pipe"; execution = i)[1] ==
              fill(Float64(i), 4, 3)
    end
    @test_throws "positions 4 (UNWRITTEN) are not WRITTEN" IS.read_dataset(
        reader,
        "model",
        "FlowVariable__Pipe";
        execution = n + 1,
    )
end
