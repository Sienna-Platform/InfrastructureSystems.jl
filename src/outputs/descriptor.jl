"Upper bound of the byte size of one dataset chunk."
const MAX_CHUNK_BYTES = 1024 * 1024

_initial_chunk(axis::OutputAxis) = max(axis_length(axis), 1)
_initial_chunk(::ExecutionAxis) = 1

function _chunk_shape(axes::Vector{<:OutputAxis}, itemsize::Int)
    chunks = Int[_initial_chunk(axis) for axis in axes]
    shrinkable = [i for (i, axis) in enumerate(axes) if !is_append_axis(axis)]
    sort!(shrinkable; by = i -> (!shrinks_first(axes[i]), i))
    for i in shrinkable
        # Product of the other chunk lengths, capped at MAX_CHUNK_BYTES so it cannot overflow.
        others = 1
        for (j, len) in enumerate(chunks)
            if j != i
                others = min(others * min(len, MAX_CHUNK_BYTES), MAX_CHUNK_BYTES)
            end
        end
        chunks[i] = clamp(MAX_CHUNK_BYTES ÷ (itemsize * others), 1, chunks[i])
    end
    return chunks
end

# The `PathName` and `SnakeName` rules of the outputs schema.
const _PATH_NAME_REGEX = r"\A(?!\.{1,2}\z)[^/\\]+\z"
const _SNAKE_NAME_REGEX = r"\A[a-z][a-z0-9_]*\z"

_annotation_value(x::AbstractString, ::AbstractString, ::AbstractString) = String(x)
_annotation_value(x::Bool, ::AbstractString, ::AbstractString) = x

function _annotation_value(x::Integer, name::AbstractString, key::AbstractString)
    if !(typemin(Int64) <= x <= typemax(Int64))
        throw(
            ArgumentError(
                "dataset $name: annotation \"$key\" has the value $x, which is outside the Int64 range",
            ),
        )
    end
    return Int64(x)
end

# JSON has no NaN or infinity.
function _annotation_value(x::AbstractFloat, name::AbstractString, key::AbstractString)
    value = Float64(x)
    if !isfinite(value)
        throw(
            ArgumentError(
                "dataset $name: annotation \"$key\" has the value $x, which is not a finite Float64",
            ),
        )
    end
    return value
end

function _annotation_value(x, name::AbstractString, key::AbstractString)
    throw(
        ArgumentError(
            "dataset $name: annotation \"$key\" has the value $(repr(x)) of type $(typeof(x)), not a string, a number, or a boolean",
        ),
    )
end

"""
Build the `OutputDataset` of one entry. `name` identifies the dataset in its model and is
one path segment: not empty, not `.` or `..`, and without a slash or backslash.
`entry_type` names the producer's type for the values. `axes` gives the axes of the dataset
in storage order. `qualifiers` maps lower snake case keys to string values that tell apart
datasets of one entry type on the same rows. `annotations` maps keys to string, number, or
boolean values that only the readers of one convention use; a number is a finite float or
an integer in the `Int64` range. `unit_system` is `IS.SU`,
`IS.CU`, or `IS.NU`; `natural_units` gives the `allowed_units` entry (for example `"rad"`)
and is required only for `IS.NU`. The chunk size is 1 on an append axis and at least 1 on
every axis. A chunk holds at most `MAX_CHUNK_BYTES`: the axes that `shrinks_first` marks
shrink first, then the other non-append axes in order. The default is no filters;
`filters = ["shuffle", "deflate:3"]` turns compression on. The descriptor fills
`status_axis`: the execution axis of `axes`, else its time axis, else `""`. Throw
`ArgumentError` that names the dataset for a bad name, qualifier key, annotation value, or
dtype.
"""
function dataset_descriptor(
    name::AbstractString,
    entry_type::AbstractString,
    axes::Vector{<:OutputAxis};
    quantity_kind::AbstractString,
    unit_system::AbstractUnitSystem,
    natural_units::AbstractString = "",
    qualifiers::AbstractDict{<:AbstractString, <:AbstractString} = Dict{String, String}(),
    annotations::AbstractDict{<:AbstractString} = Dict{String, AnnotationValue}(),
    dtype::String = "f64",
    filters::Vector{String} = String[],
)
    if !occursin(_PATH_NAME_REGEX, name)
        throw(
            ArgumentError(
                "dataset name \"$name\" is not one path segment: it is empty, \".\", or \"..\", or has a slash or backslash",
            ),
        )
    end
    for key in keys(qualifiers)
        if !occursin(_SNAKE_NAME_REGEX, key)
            throw(
                ArgumentError(
                    "dataset $name: qualifier key \"$key\" is not lower snake case",
                ),
            )
        end
    end
    if !haskey(_DTYPES, dtype)
        throw(ArgumentError("dataset $name: unknown dtype \"$dtype\""))
    end
    return OutputDataset(
        String(name),
        String(entry_type),
        Dict{String, String}(String(k) => String(v) for (k, v) in qualifiers),
        Dict{String, AnnotationValue}(
            String(k) => _annotation_value(v, name, k) for (k, v) in annotations
        ),
        String[axis_name(axis) for axis in axes],
        dtype,
        _DTYPES[dtype][2],
        String(quantity_kind),
        unit_system,
        output_units(unit_system, natural_units, entry_type),
        _chunk_shape(axes, sizeof(_DTYPES[dtype][1])),
        filters,
        _expected_status_axis(axes),
    )
end
