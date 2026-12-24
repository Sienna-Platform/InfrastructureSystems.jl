abstract type AbstractOptimizationContainer end

"""
Abstract supertype for optimization container key type tags (such as [`VariableType`](@ref),
[`ConstraintType`](@ref), [`AuxVariableType`](@ref), [`ParameterType`](@ref), and
[`ExpressionType`](@ref)).
"""
abstract type OptimizationKeyType end

"""
Abstract supertype for optimization decision variable key types.
"""
abstract type VariableType <: OptimizationKeyType end

"""
Abstract supertype for optimization constraint key types.
"""
abstract type ConstraintType <: OptimizationKeyType end

"""
Abstract supertype for optimization auxiliary variable key types.
"""
abstract type AuxVariableType <: OptimizationKeyType end

"""
Abstract supertype for optimization parameter key types.
"""
abstract type ParameterType <: OptimizationKeyType end

abstract type InitialConditionType <: OptimizationKeyType end

"""
Abstract supertype for optimization expression key types.
"""
abstract type ExpressionType <: OptimizationKeyType end

"""
Return `true` if results for the given [`OptimizationKeyType`](@ref) (or
[`OptimizationContainerKey`](@ref)) should be scaled from per-unit to natural units by
multiplying by `base_power` when read.

Defaults to `false` for [`VariableType`](@ref), [`ConstraintType`](@ref),
[`AuxVariableType`](@ref), [`ExpressionType`](@ref), and [`ParameterType`](@ref). Override
for concrete key types whose stored results should be converted to natural units.
"""
function convert_result_to_natural_units end

convert_result_to_natural_units(::Type{<:VariableType}) = false
convert_result_to_natural_units(::Type{<:ConstraintType}) = false
convert_result_to_natural_units(::Type{<:AuxVariableType}) = false
convert_result_to_natural_units(::Type{<:ExpressionType}) = false
convert_result_to_natural_units(::Type{<:ParameterType}) = false

"""
Return `true` if values for the given [`OptimizationKeyType`](@ref) (or
[`OptimizationContainerKey`](@ref)) should be written to the optimization results store.

Defaults to `true` for [`VariableType`](@ref), [`ConstraintType`](@ref), and
[`AuxVariableType`](@ref), and `false` for [`ExpressionType`](@ref) and
[`ParameterType`](@ref). Override for concrete key types to customize result serialization.
"""
function should_write_resulting_value end

should_write_resulting_value(::Type{<:VariableType}) = true
should_write_resulting_value(::Type{<:ConstraintType}) = true
should_write_resulting_value(::Type{<:AuxVariableType}) = true
should_write_resulting_value(::Type{<:ExpressionType}) = false
# TODO: Piecewise linear parameter are broken to write
should_write_resulting_value(::Type{<:ParameterType}) = false

"""
Abstract supertype for parameters that appear on the right-hand side of optimization
constraints.
"""
abstract type RightHandSideParameter <: ParameterType end

abstract type ObjectiveFunctionParameter <: ParameterType end

"""
Abstract supertype for right-hand-side parameters populated from component time series data.
"""
abstract type TimeSeriesParameter <: RightHandSideParameter end

"""
Optimization Container construction stage
"""
abstract type ConstructStage end

"""
First [`ConstructStage`](@ref) of optimization model construction, used to allocate and
register variables, parameters, and expressions before constraints are added.
"""
struct ArgumentConstructStage <: ConstructStage end

"""
Second [`ConstructStage`](@ref) of optimization model construction, used to build
constraints, objective terms, and dual containers from arguments created in
[`ArgumentConstructStage`](@ref).
"""
struct ModelConstructStage <: ConstructStage end
