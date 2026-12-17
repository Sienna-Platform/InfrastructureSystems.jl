"""
Return the label that an outputs axis stores for a component or supplemental attribute: the
component name. A supplemental attribute type has no label rule in IS. A package that puts
attributes on a component axis implements `output_label` for its attribute types.
"""
function output_label end
output_label(c::InfrastructureSystemsComponent) = get_name(c)

function output_label(a::SupplementalAttribute)
    throw(
        ArgumentError(
            "supplemental attribute type $(typeof(a)) has no output label: implement IS.output_label for it",
        ),
    )
end

function _resolve_id(data::SystemData, id::Int, where_::AbstractString)
    # Components and supplemental attributes share one id stream, so an id names one object.
    if haskey(data.component_ids, id)
        return get_component(data, id)
    end
    try
        return get_supplemental_attribute(data, id)
    catch e
        e isa ArgumentError || rethrow()
        throw(
            ArgumentError(
                "$where_: id $id is neither a component nor a supplemental attribute of the System",
            ),
        )
    end
end

function _column_where(model_name, name, j, column::ComponentAxisColumn)
    return "model $model_name axis $name column $j ($(column.component_type))"
end

# Compare by name: a parametric type such as `Reserve{Up}` has the column type "Reserve".
_type_name(entity) = string(nameof(typeof(entity)))

function _check_column(
    model_name::AbstractString,
    name::AbstractString,
    j::Int,
    column::ComponentAxisColumn,
    ids::Matrix{Int64},
    labels::Matrix{String},
    data::SystemData,
)
    where_ = _column_where(model_name, name, j, column)
    for i in axes(ids, 2)
        id = ids[j, i]
        entity = _resolve_id(data, id, where_)
        found = _type_name(entity)
        if found != column.component_type
            throw(
                ArgumentError(
                    "$where_: id $id is a $found, column type is $(column.component_type)",
                ),
            )
        end
        label = output_label(entity)
        if label != labels[j, i]
            throw(
                ArgumentError(
                    "$where_: id $id is named $label in the System, label is $(labels[j, i])",
                ),
            )
        end
    end
    return
end

function _check_member(
    where_::AbstractString,
    id::Int64,
    expected::AbstractString,
    data::SystemData,
)
    entity = _resolve_id(data, id, where_)
    found = _type_name(entity)
    if found != expected
        throw(
            ArgumentError(
                "$where_: member id $id is a $found, member type is $expected",
            ),
        )
    end
    return
end

function _validate_axis(
    model_name::AbstractString,
    name::AbstractString,
    axis::ComponentAxis,
    axis_data::AxisData,
    data::SystemData,
)
    _check_axis_data(model_name, name, axis, axis_data)
    for j in eachindex(axis.columns)
        _check_column(
            model_name, name, j, axis.columns[j], axis_data.ids, axis_data.labels, data,
        )
    end
    return
end

function _validate_axis(
    model_name::AbstractString,
    name::AbstractString,
    axis::AggregateAxis,
    axis_data::AggregateAxisData,
    data::SystemData,
)
    _check_axis_data(model_name, name, axis, axis_data)
    for (row, label) in enumerate(axis_data.labels)
        where_ = "model $model_name axis $name row $row ($label)"
        for (id, expected) in
            zip(get_member_ids(axis_data, row), get_member_types(axis_data, row))
            _check_member(where_, id, expected, data)
        end
    end
    return
end

"""
Check the component and aggregate axes of the model `model_name` against `data`. First reject
a stored axis that holds one row twice and an aggregate row that names one member twice, as
[`open_outputs_writer`](@ref) does. For every member of every aggregate row, the id must
resolve to a component or supplemental attribute of `data` and its type name must equal the
stored member type. For every component column and
every row, the id must resolve to a component or supplemental attribute of `data`, its type name
(`string(nameof(typeof(entity)))`, without type parameters) must equal the column's
`component_type`, and its label (see `output_label`) must equal the stored label. Throw
`ArgumentError` on the first mismatch, missing id, or attribute type without a label rule. The
error names the model, the axis, the column index and type or the row and label, the id, and
the type found. Then apply the row check of the same-entry-type rule to the stored rows, as
[`open_outputs_writer`](@ref) does. Return `nothing`.
"""
function validate_components(
    reader::OutputsReader,
    model_name::AbstractString,
    data::SystemData,
)
    model = _find_model(reader.document, model_name)
    axis_data = Dict{String, AbstractAxisData}()
    HDF5.h5open(_h5_path(reader), "r") do f
        for axis in sort!(filter(_is_entity_axis, model.axes); by = axis_name)
            name = axis_name(axis)
            stored = _read_axis_data(f, model_name, name, axis)
            _validate_axis(model_name, name, axis, stored, data)
            axis_data[name] = stored
        end
    end
    _check_shared_rows(model, axis_data)
    return nothing
end
