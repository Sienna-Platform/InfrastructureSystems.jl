isdefined(Base, :__precompile__) && __precompile__()

module InfrastructureSystems

# Cost aliases don't display properly unless they are exported from IS
export LinearCurve, QuadraticCurve
export PiecewisePointCurve, PiecewiseIncrementalCurve, PiecewiseAverageCurve
export TimeSeriesLinearCurve, TimeSeriesQuadraticCurve, TimeSeriesPiecewisePointCurve
export TimeSeriesPiecewiseIncrementalCurve, TimeSeriesPiecewiseAverageCurve

# Units interface: declared here, methods implemented by domain packages
# (e.g., PowerSystems.jl provides power-domain `get_value`/`set_value` methods).
# Domain packages must EXTEND (add methods to), not own/redefine, these generics.
"Get a field value with optional unit conversion. Methods are provided by domain packages. Domain packages must EXTEND (add methods to), not own/redefine, this generic."
function get_value end
"Set a field value with optional unit conversion. Methods are provided by domain packages. Domain packages must EXTEND (add methods to), not own/redefine, this generic."
function set_value end
export get_value, set_value

# Time-series accessor exports. These getters/setters are defined on the time
# series data types and on `TimeSeriesMetadata`, the catalog row. A
# `TimeSeriesKey` answers only `get_association_id` and `get_time_series_type`:
# everything else is a column the store owns, read from a row.
export get_count
export get_features
export get_horizon
export get_initial_timestamp
export get_interval
export get_length
export get_name
export get_percentiles
export get_resolution
export get_scenario_count
export get_time_series_type
export set_name!

import Base: @kwdef
import DataFrames
import EnumX
import DataFrames: DataFrame
import Dates
import HDF5
import JSON
import TimeZones
import GeoJSON
import OpenAPI
import InfrastructureCoreOpenAPIModels
import InfrastructureTimeSeriesOpenAPIModels
import InfrastructureOutputSchemas
import Logging
import Random
import Pkg
import PrettyTables
import Printf: @sprintf
import SHA
import StringTemplates
import TerminalLoggers: TerminalLogger, ProgressLevel
import TimeSeries
import InfraStore
import Mmap
import ZipArchives
import TimerOutputs
import TOML
import Unitful
using DataStructures: OrderedDict, SortedDict
using LinearAlgebra: norm, dot

using DocStringExtensions

@template (FUNCTIONS, METHODS) = """
                                 $(TYPEDSIGNATURES)
                                 $(DOCSTRING)
                                 """

# Policy: IS generally does NOT export functions, to avoid name clashes with
# downstream packages. The single sanctioned exception is the units-interface
# generics `get_value`/`set_value` (exported above): the struct-generator template
# emits methods that extend `IS.get_value`/`IS.set_value`, and cost-alias display
# relies on their export. Do not add other exports.

"""
Base type for any struct in the Sienna packages.
All structs must implement a kwarg-only constructor to allow deserializing from a Dict.
"""
abstract type InfrastructureSystemsType end

"""
Base type for structs that are stored in a system.

Required interface functions for subtypes:

  Note: InfrastructureSystems provides default implementations for these methods that
  depend on the struct field names `name` and `internal`.
  If subtypes have different field names, they must implement these methods.
  - get_name()
  - set_name_internal!()
  - get_internal()

Warning: Subtypes should not implement the function
  set_name!(::InfrastructureSystemsComponent, name).
  InfrastructureSystems uses the component name in internal data structures, so it is not
  safe to change the name of a component after it has been added to a system.
  InfrastructureSystems provides set_name!(data::SystemData, component, name) for this
  purpose.

Optional interface functions:

  Subtypes must implement this method. The default throws a `NotImplementedError`.
  - get_available()
  Subtypes must implement this method. The default throws a `NotImplementedError`.
  - set_available!()

Subtypes may contain time series and be associated with supplemental attributes.
Those behaviors can be modified with these methods:
  - supports_supplemental_attributes()
  - supports_time_series()
"""
abstract type InfrastructureSystemsComponent <: InfrastructureSystemsType end

"""
Base type for auxillary structs. These should not be stored in a system.
"""
abstract type DeviceParameter <: InfrastructureSystemsType end

"""
Base type for structs that store supplemental attributes

Required interface functions for subtypes:

  - get_internal()

Optional interface functions:

  - [`get_id`](@ref)
  - [`supports_time_series`](@ref)

All subtypes must include an instance of [`ComponentIDs`](@ref) in order to track
components attached to each attribute.
"""
abstract type SupplementalAttribute <: InfrastructureSystemsType end

"Return true if the component is available. Subtypes must implement this method."
get_available(value::InfrastructureSystemsComponent) =
    throw(NotImplementedError("get_available", typeof(value)))

"Set the availability of the component. Subtypes must implement this method."
set_available!(value::InfrastructureSystemsComponent, val) =
    throw(NotImplementedError("set_available!", typeof(value)))

"Return the name of the component."
get_name(value::InfrastructureSystemsComponent) = value.name

"Return true if the component supports supplemental attributes."
supports_supplemental_attributes(::InfrastructureSystemsComponent) = true

"Return true if the component supports time series."
supports_time_series(::InfrastructureSystemsComponent) = false

"Return true if the supplemental attribute supports time series."
supports_time_series(::SupplementalAttribute) = false

"Set the name of the component. Must only be called by InfrastructureSystems."
function set_name_internal!(value::InfrastructureSystemsComponent, name)
    value.name = name
    return
end

get_internal(value::InfrastructureSystemsComponent) = value.internal

include("common.jl")
include("relative_units.jl")
using .RelativeUnits:
    AbstractUnitSystem,
    AbstractRelativeUnit,
    ComponentBaseUnit,
    SystemBaseUnit,
    NaturalUnit,
    CU,
    SU,
    NU,
    display_units_arg,
    unitful_variant,
    display_string
# Names not exported from the submodule are pulled in explicitly so the
# `IS._strip_units(...)` / `IS.convert_cost_coefficient(...)` call sites work.
using .RelativeUnits:
    _strip_units, convert_cost_coefficient, display_base_label, display_value
include("per_unit.jl")
using .PerUnit: resolve_per_unit
include("commodity_units.jl")
include("random_seed.jl")
include("utils/timers.jl")
include("utils/assert_op.jl")
include("utils/recorder_events.jl")
include("utils/flatten_iterator_wrapper.jl")
include("utils/generate_struct_files.jl")
include("utils/generate_structs.jl")
include("utils/lazy_dict_from_iterator.jl")
include("utils/logging.jl")
include("utils/stdout_redirector.jl")
include("function_data/function_data.jl")
include("utils/utils.jl")
include("definitions.jl")
include("internal.jl")
include("store.jl")
include("abstract_time_series.jl")
include("forecasts.jl")
include("static_time_series.jl")
include("time_series_parameters.jl")
include("containers.jl")
include("component_container.jl")
include("component_ids.jl")
include("geographic_supplemental_attribute.jl")
include("data_source_supplemental_attribute.jl")
include("openapi_converters.jl")
include("time_series_normalization.jl")
include("time_series_axes.jl")
include("single_time_series.jl")
include("non_sequential_time_series.jl")
include("deterministic_single_time_series.jl")
include("deterministic.jl")
include("probabilistic.jl")
include("scenarios.jl")
include("time_series_structs.jl")
include("function_data/time_series_function_data.jl")
include("time_series_context.jl")
include("time_series_manager.jl")
include("time_series_interface.jl")
include("infrastore.jl")
include("time_series_cache.jl")
include("time_series_utils.jl")
include("supplemental_attribute_associations.jl")
include("supplemental_attribute_manager.jl")
include("components.jl")
include("iterators.jl")
include("component.jl")
include("serialization.jl")
include("system_data.jl")
# After system_data.jl: the bulk catalog reads take a `SystemData`.
include("openapi_associations.jl")
include("subsystems.jl")
include("validation.jl")
include("component_selector.jl")
include("outputs.jl")
include("outputs/iso_duration.jl")
include("utils/print.jl")
include("utils/print_pt.jl")
include("utils/test.jl")
include("units.jl")
include("value_curve.jl")
include("sienna_archive.jl")
include("time_series_value_curve.jl")
include("cost_aliases.jl")
include("function_data/convexity_checks.jl")
include("value_curve_with_units.jl")
include("production_variable_cost_curve.jl")
include("loss_curve.jl")
include("function_data/make_convex.jl")
include("Simulation/Simulation.jl")
include("outputs/types.jl")
include("outputs/document.jl")
include("outputs/axes.jl")
include("outputs/descriptor.jl")
include("outputs/openapi_serde.jl")
include("outputs/part_status.jl")
include("outputs/row_buffer.jl")
include("outputs/hdf5_writer.jl")
include("outputs/reader.jl")
include("outputs/reopen.jl")
include("outputs/copy.jl")
include("outputs/validate_components.jl")
include("InfrastructureMatrices/InfrastructureMatrices.jl")

end # module
