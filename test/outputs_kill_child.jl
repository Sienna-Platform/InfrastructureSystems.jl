# Child of the kill test in test_outputs_kill.jl: writes and flushes executions 1 to n,
# writes execution n + 1 without a flush, prints READY, and waits to be killed.
using InfrastructureSystems
using Dates
const IS = InfrastructureSystems

dir = ARGS[1]
n = parse(Int, ARGS[2])
uuid = "11111111-2222-3333-4444-555555555555"
execution = IS.ExecutionAxis(DateTime(2024, 1, 1), Hour(1), n + 2)
horizon = IS.HorizonAxis(Minute(15), 4)
pipe = IS.ComponentAxis([IS.ComponentAxisColumn("Pipe")], 3)
dataset = IS.dataset_descriptor("FlowVariable__Pipe", "FlowVariable",
    IS.OutputAxis[execution, pipe, horizon];
    quantity_kind = "VolumeFlow", unit_system = IS.NU, natural_units = "m3/s")
model = IS.OutputsModel(; name = "model", model_type = "decision",
    source_data_uuid = uuid, supports_realized_values_post_calculation = false,
    settings = Dict{String, Any}(), axes = IS.OutputAxis[execution, horizon, pipe],
    datasets = [dataset])
doc = IS.OutputsDocument("single", IS.ProducerInfo("KillTest", "0.1.0", "julia $VERSION"),
    Dict(uuid => "system-1"), [model])
w = IS.open_outputs_writer(dir, doc;
    axis_data = Dict(("model", "Pipe") => IS.AxisData(Int64[1 2 3], ["p1" "p2" "p3"])))
mkpath(joinpath(dir, "system-1"))
for i in 1:n
    IS.write_execution!(w, "model", "FlowVariable__Pipe", fill(Float64(i), 4, 3), i)
end
flush(w)
IS.write_execution!(w, "model", "FlowVariable__Pipe", fill(Float64(n + 1), 4, 3), n + 1)
println(stdout, "READY")
flush(stdout)
readline(stdin)
