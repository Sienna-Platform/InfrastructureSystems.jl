"""
Supertype of the axes of an outputs dataset.
"""
abstract type OutputAxis end

"""
Axis of regularly spaced timestamps.
"""
struct TimeAxis <: OutputAxis
    initial_timestamp::Dates.DateTime
    resolution::Dates.Millisecond
    length::Int
end

"""
Axis of the start times of the executions of a model.
"""
struct ExecutionAxis <: OutputAxis
    initial_timestamp::Dates.DateTime
    interval::Dates.Millisecond
    count::Int
end

"""
Axis of the steps of a forecast horizon.
"""
struct HorizonAxis <: OutputAxis
    resolution::Dates.Millisecond
    horizon_count::Int
end

"""
One component type of a component axis.
"""
struct ComponentAxisColumn
    component_type::String
end

"""
Axis of components. `subset` is `""` when the axis has no subset.
"""
struct ComponentAxis <: OutputAxis
    columns::Vector{ComponentAxisColumn}
    length::Int
    subset::String
end

ComponentAxis(columns, length) = ComponentAxis(columns, length, "")

"""
Axis of named labels.
"""
struct LabelAxis <: OutputAxis
    name::String
    labels::Vector{String}
end

"""
Axis with one row for each set of entities that has no id of its own. `subset` is `""` when
the axis has no subset. The members of each row are stored in the `AggregateAxisData`.
"""
struct AggregateAxis <: OutputAxis
    name::String
    length::Int
    subset::String
end

AggregateAxis(name::AbstractString, length::Int) = AggregateAxis(name, length, "")

"""
Value of a dataset annotation: a string, a number, or a boolean.
"""
const AnnotationValue = Union{String, Int64, Float64, Bool}

"""
Description of one dataset of the HDF5 file. `name` identifies the dataset in its model.
`entry_type` names the producer's type for the values. `qualifiers` holds named constants
that tell apart datasets of one entry type on the same rows. `annotations` holds facts that
only the readers of one convention use. `status_axis` is the axis the status array runs
along, `""` when the dataset has one status cell; [`dataset_descriptor`](@ref) fills it.
"""
struct OutputDataset
    name::String
    entry_type::String
    qualifiers::Dict{String, String}
    annotations::Dict{String, AnnotationValue}
    axes::Vector{String}
    dtype::String
    fill_value::Union{String, Float64, Int64, Bool}
    quantity_kind::String
    unit_system::AbstractUnitSystem
    units::String
    chunks::Vector{Int}
    filters::Vector{String}
    status_axis::String
end

"""
Quantity kind, unit system, and units of a table column.
"""
struct ColumnUnits
    quantity_kind::String
    unit_system::AbstractUnitSystem
    units::String
end

"""
Column of an output table. Build a column with no units from a name and a dtype. Build a
column with units from a name, a dtype, a quantity kind, a unit system, and units.
"""
struct OutputColumn
    name::String
    dtype::String
    unit_info::Union{Nothing, ColumnUnits}
end

OutputColumn(name, dtype) = OutputColumn(name, dtype, nothing)

function OutputColumn(name, dtype, quantity_kind, unit_system, units)
    return OutputColumn(name, dtype, ColumnUnits(quantity_kind, unit_system, units))
end

"""
Table of an outputs model. `length` is the number of rows.
"""
struct OutputTable
    name::String
    length::Int
    columns::Vector{OutputColumn}
end

"""
One attachment of an outputs model: a group of `outputs.h5` that a producer writes and IS does not interpret.
"""
Base.@kwdef struct OutputAttachment
    name::String
    format::String
    format_version::Int
end

"""
One model of an outputs document, with its axes, datasets, tables, and attachments.
"""
Base.@kwdef struct OutputsModel
    name::String
    model_type::String
    source_data_uuid::String
    supports_realized_values_post_calculation::Bool
    settings::Dict{String, Any}
    axes::Vector{OutputAxis}
    datasets::Vector{OutputDataset}
    tables::Vector{OutputTable} = OutputTable[]
    attachments::Vector{OutputAttachment} = OutputAttachment[]
end

"""
Package, package version, and runtime of the producer of a document, for example `"julia 1.11.4"` or `"python 3.12.1"`.
"""
struct ProducerInfo
    package::String
    version::String
    runtime::String
end

"""
The content of `outputs.json`.
"""
struct OutputsDocument
    schema_version::String
    kind::String
    producer::ProducerInfo
    created_at::TimeZones.ZonedDateTime
    status::Simulation.RunStatus.Value
    systems::Dict{String, String}
    simulation::Simulation.AbstractSimulation
    models::Vector{OutputsModel}
end

"""
Build a document from the producer fields. IS fills `schema_version`, `created_at` (now, in
UTC), and the status `RUNNING`. The method without `simulation` gives a document with no
simulation.
"""
function OutputsDocument(kind, producer, systems, models, simulation)
    return OutputsDocument(
        OUTPUTS_SCHEMA_VERSION,
        kind,
        producer,
        TimeZones.now(TimeZones.tz"UTC"),
        Simulation.RunStatus.RUNNING,
        systems,
        simulation,
        models,
    )
end

function OutputsDocument(kind, producer, systems, models)
    return OutputsDocument(kind, producer, systems, models, Simulation.NoSimulation())
end

"""
Return the initial timestamp of the axis.
"""
get_initial_timestamp(axis::Union{TimeAxis, ExecutionAxis}) = axis.initial_timestamp

"""
Return the resolution of the axis as `Dates.Millisecond`.
"""
get_resolution(axis::Union{TimeAxis, HorizonAxis}) = axis.resolution

"""
Return the interval of the execution axis as `Dates.Millisecond`.
"""
get_interval(axis::ExecutionAxis) = axis.interval

"""
Return the full horizon of the axis as `Dates.Millisecond`. Throw `OverflowError` when the
horizon is too long for `Int64` milliseconds.
"""
function get_horizon(axis::HorizonAxis)
    ms = Base.checked_mul(axis.horizon_count, Dates.value(axis.resolution))
    return Dates.Millisecond(ms)
end

"""
Return the labels of the axis.
"""
get_labels(axis::LabelAxis) = axis.labels

"""
Return the axis names of the dataset in storage order.
"""
get_axis_names(dataset::OutputDataset) = dataset.axes

"""
Return `true` when the column has units.
"""
has_units(column::OutputColumn) = _has_units(column.unit_info)

_has_units(::ColumnUnits) = true
_has_units(::Nothing) = false

"""
Return the quantity kind of the column. Throw `ArgumentError` when the column has no units.
"""
get_quantity_kind(column::OutputColumn) =
    _unit_info(column, column.unit_info).quantity_kind

"""
Return the unit system of the column. Throw `ArgumentError` when the column has no units.
"""
get_unit_system(column::OutputColumn) = _unit_info(column, column.unit_info).unit_system

"""
Return the units of the column. Throw `ArgumentError` when the column has no units.
"""
get_units(column::OutputColumn) = _unit_info(column, column.unit_info).units

_unit_info(::OutputColumn, info::ColumnUnits) = info

function _unit_info(column::OutputColumn, ::Nothing)
    throw(ArgumentError("column $(column.name) has no units"))
end

"""
Return the `status` of the `OutputsDocument`.
"""
get_status(doc::OutputsDocument) = doc.status

"""
Return the `models` of the `OutputsDocument`.
"""
get_models(doc::OutputsDocument) = doc.models

"""
Return the `systems` of the `OutputsDocument`.
"""
get_systems(doc::OutputsDocument) = doc.systems

"""
Return the `schema_version` of the `OutputsDocument`.
"""
get_schema_version(doc::OutputsDocument) = doc.schema_version

"""
Return the `kind` of the `OutputsDocument`.
"""
get_kind(doc::OutputsDocument) = doc.kind

"""
Return the `ProducerInfo` of the `OutputsDocument`.
"""
get_producer(doc::OutputsDocument) = doc.producer

"""
Return the `created_at` of the `OutputsDocument`.
"""
get_created_at(doc::OutputsDocument) = doc.created_at

"""
Return the `package` of the `ProducerInfo`.
"""
get_package(producer::ProducerInfo) = producer.package

"""
Return the `version` of the `ProducerInfo`.
"""
get_version(producer::ProducerInfo) = producer.version

"""
Return the `runtime` of the `ProducerInfo`.
"""
get_runtime(producer::ProducerInfo) = producer.runtime

"""
Return the `name` of the `OutputsModel`.
"""
get_name(model::OutputsModel) = model.name

"""
Return the `model_type` of the `OutputsModel`.
"""
get_model_type(model::OutputsModel) = model.model_type

"""
Return the `source_data_uuid` of the `OutputsModel`.
"""
get_source_data_uuid(model::OutputsModel) = model.source_data_uuid

"""
Return the `settings` of the `OutputsModel`.
"""
get_settings(model::OutputsModel) = model.settings

"""
Return the `datasets` of the `OutputsModel`.
"""
get_datasets(model::OutputsModel) = model.datasets

"""
Return the axes of the `OutputsModel`.
"""
get_axes(model::OutputsModel) = model.axes

"""
Return the `supports_realized_values_post_calculation` of the `OutputsModel`.
"""
get_supports_realized_values_post_calculation(model::OutputsModel) =
    model.supports_realized_values_post_calculation

"""
Return the `attachments` of the `OutputsModel`.
"""
get_attachments(model::OutputsModel) = model.attachments

"""
Return the `tables` of the `OutputsModel`.
"""
get_tables(model::OutputsModel) = model.tables

"""
Return the `name` of the `OutputAttachment`.
"""
get_name(attachment::OutputAttachment) = attachment.name

"""
Return the `format` of the `OutputAttachment`.
"""
get_format(attachment::OutputAttachment) = attachment.format

"""
Return the `format_version` of the `OutputAttachment`.
"""
get_format_version(attachment::OutputAttachment) = attachment.format_version

"""
Return the `name` of the `OutputDataset`.
"""
get_name(dataset::OutputDataset) = dataset.name

"""
Return the `entry_type` of the `OutputDataset`.
"""
get_entry_type(dataset::OutputDataset) = dataset.entry_type

"""
Return the `qualifiers` of the `OutputDataset`.
"""
get_qualifiers(dataset::OutputDataset) = dataset.qualifiers

"""
Return the `annotations` of the `OutputDataset`.
"""
get_annotations(dataset::OutputDataset) = dataset.annotations

"""
Return the quantity kind of the `OutputDataset`.
"""
get_quantity_kind(dataset::OutputDataset) = dataset.quantity_kind

"""
Return the unit system of the `OutputDataset`.
"""
get_unit_system(dataset::OutputDataset) = dataset.unit_system

"""
Return the units label of the `OutputDataset`.
"""
get_units(dataset::OutputDataset) = dataset.units

"""
Return the `chunks` of the `OutputDataset`.
"""
get_chunks(dataset::OutputDataset) = dataset.chunks

"""
Return the `dtype` of the `OutputDataset`.
"""
get_dtype(dataset::OutputDataset) = dataset.dtype

"""
Return the `fill_value` of the `OutputDataset`.
"""
get_fill_value(dataset::OutputDataset) = dataset.fill_value

"""
Return the `filters` of the `OutputDataset`.
"""
get_filters(dataset::OutputDataset) = dataset.filters

"""
Return `true` when the status array of the `OutputDataset` runs along one of its axes, that
is, when the dataset has an execution or a time axis.
"""
has_status_axis(dataset::OutputDataset) = !isempty(dataset.status_axis)

"""
Return the name of the axis that the status array of the `OutputDataset` runs along: the
execution axis when the dataset has one, otherwise the time axis. Throw `ArgumentError` for
a dataset with neither; see [`has_status_axis`](@ref).
"""
function get_status_axis(dataset::OutputDataset)
    if !has_status_axis(dataset)
        throw(ArgumentError("dataset $(dataset.name) has no status axis"))
    end
    return dataset.status_axis
end

"""
Return the `columns` of the `ComponentAxis`.
"""
get_columns(axis::ComponentAxis) = axis.columns

"""
Return the `component_type` of the `ComponentAxisColumn`.
"""
get_component_type(column::ComponentAxisColumn) = column.component_type

"""
Return the `name` of the `OutputTable`.
"""
get_name(table::OutputTable) = table.name

"""
Return the `length` of the `OutputTable`.
"""
get_length(table::OutputTable) = table.length

"""
Return the `columns` of the `OutputTable`.
"""
get_columns(table::OutputTable) = table.columns

"""
Return the `name` of the `OutputColumn`.
"""
get_name(column::OutputColumn) = column.name

"""
Return the `dtype` of the `OutputColumn`.
"""
get_dtype(column::OutputColumn) = column.dtype
