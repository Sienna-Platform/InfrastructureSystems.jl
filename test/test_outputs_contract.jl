# The calls that InfrastructureOptimizationModels, PowerOperationsModels, PowerAnalytics,
# PowerSimulations and PowerSystems use, with their argument and keyword names.

@testset "outputs contract: the IS signatures exist" begin
    W, R = IS.OutputsWriter, IS.OutputsReader
    @test hasmethod(IS.dataset_descriptor, Tuple{String, String, Vector{IS.OutputAxis}},
        (
            :quantity_kind,
            :unit_system,
            :natural_units,
            :qualifiers,
            :annotations,
            :dtype,
            :filters,
        ))
    @test hasmethod(
        IS.open_outputs_writer,
        Tuple{String, IS.OutputsDocument},
        (:axis_data, :check),
    )
    @test hasmethod(IS.write_execution!, Tuple{W, String, String, Array{Float64, 2}, Int})
    @test hasmethod(IS.write_values!, Tuple{W, String, String, Array{Float64, 2}})
    @test hasmethod(
        IS.write_rows!,
        Tuple{W, String, String, Array{Float64, 2}, UnitRange{Int}},
    )
    @test hasmethod(
        IS.write_table_rows!,
        Tuple{W, String, String, NamedTuple, UnitRange{Int}},
    )
    @test hasmethod(IS.mark_skipped!, Tuple{W, String, UnitRange{Int}})
    @test hasmethod(flush, Tuple{W})
    @test hasmethod(close, Tuple{W})
    @test hasmethod(IS.reopen_outputs_writer, Tuple{String}, (:check,))
    @test hasmethod(IS.finalize!, Tuple{W}, (:status,))
    @test hasmethod(IS.abort!, Tuple{W})
    @test hasmethod(
        IS.copy_outputs_range!,
        Tuple{W, R, String, UnitRange{Int}, Int},
        (:tables,),
    )
    @test hasmethod(
        IS.read_dataset,
        Tuple{R, String, String},
        (:execution, :require_written),
    )
    @test hasmethod(
        IS.read_dataset,
        Tuple{Type{Float64}, R, String, String},
        (:execution, :require_written),
    )
    @test hasmethod(IS.read_part_status, Tuple{R, String, String})
    @test hasmethod(IS.read_table, Tuple{R, String, String}, (:require_written,))
    @test hasmethod(IS.read_table_status, Tuple{R, String, String})
    @test hasmethod(IS.TimeSeriesManager, Tuple{},
        (
            :data_store,
            :in_memory,
            :read_only,
            :directory,
            :compression,
            :loaded_without_time_series,
        ))
    @test hasmethod(IS.loaded_without_time_series, Tuple{IS.TimeSeriesManager})
    @test hasmethod(IS.time_series_key_from_openapi, Tuple{NamedTuple})
    @test hasmethod(IS.write_system_bundle, Tuple{Any, String})
end
