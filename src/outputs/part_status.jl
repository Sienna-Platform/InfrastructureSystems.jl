"""
Status of one part of an outputs artifact. A part is one position of a dataset's
`status_axis`, a whole dataset without a status axis, or one table row.

  - `UNWRITTEN`: the part holds the fill value because no value was written.
  - `WRITTEN`: the part holds the values that the producer wrote.
  - `SKIPPED`: the part holds the fill value on purpose, for example after a failed solve.

`outputs.h5` stores one `UInt8` code per part in `/<model name>/status/datasets/<dataset name>`
and `/<model name>/status/tables/<table name>`.
"""
@scoped_enum(PartStatus, UNWRITTEN = 0, WRITTEN = 1, SKIPPED = 2,)

function _dataset_status_path(model_name::AbstractString, dataset_name::AbstractString)
    return "/$model_name/status/datasets/$dataset_name"
end

function _table_status_path(model_name::AbstractString, table_name::AbstractString)
    return "/$model_name/status/tables/$table_name"
end

# Status codes of one dataset or table. `codes` describe the data that HDF5 holds. The codes
# in `dirty_first:dirty_last` changed after the last write to `h5`; the range is empty when
# `dirty_first > dirty_last`.
mutable struct _StatusArray
    h5::HDF5.Dataset
    codes::Vector{UInt8}
    dirty_first::Int
    dirty_last::Int
end

_StatusArray(h5::HDF5.Dataset, codes::Vector{UInt8}) =
    _StatusArray(h5, codes, length(codes) + 1, 0)

function _mark_dirty!(s::_StatusArray, positions::UnitRange{Int})
    if !isempty(positions)
        s.dirty_first = min(s.dirty_first, first(positions))
        s.dirty_last = max(s.dirty_last, last(positions))
    end
    return
end

function _set_status!(
    s::_StatusArray,
    positions::UnitRange{Int},
    status::PartStatus.Value,
)
    fill!(view(s.codes, positions), UInt8(status))
    _mark_dirty!(s, positions)
    return
end

function _set_codes!(
    s::_StatusArray,
    positions::UnitRange{Int},
    codes::AbstractVector{UInt8},
)
    s.codes[positions] = codes
    _mark_dirty!(s, positions)
    return
end

# Write the changed codes to HDF5.
function _write_status!(s::_StatusArray)
    dirty = (s.dirty_first):(s.dirty_last)
    if !isempty(dirty)
        s.h5[dirty] = s.codes[dirty]
        s.dirty_first = length(s.codes) + 1
        s.dirty_last = 0
    end
    return
end

_positions_with(s::_StatusArray, status::PartStatus.Value) =
    findall(==(UInt8(status)), s.codes)

# What the status array of a dataset runs along: the execution axis, the time axis, or
# nothing (one code for the whole dataset).
abstract type _StatusKind end
struct _ExecutionStatus <: _StatusKind end
struct _TimeStatus <: _StatusKind end
struct _SingleStatus <: _StatusKind end

_status_kind(::ExecutionAxis) = _ExecutionStatus()
_status_kind(::TimeAxis) = _TimeStatus()

function _status_kind(model::OutputsModel, dataset::OutputDataset)
    if !has_status_axis(dataset)
        return _SingleStatus()
    end
    return _status_kind(_find_axis(model, get_status_axis(dataset)))
end

# Number of codes in the status array of the dataset.
function _status_length(model::OutputsModel, dataset::OutputDataset)
    if !has_status_axis(dataset)
        return 1
    end
    return axis_length(_find_axis(model, get_status_axis(dataset)))
end

# Open handle of the HDF5 dataset of one dataset with what the write calls need.
# `status_dim` is the dimension of the status axis in Julia order, 0 for `_SingleStatus`.
# `expected` is the size of the slice at one position of the status axis, the whole dataset
# size for `_SingleStatus`.
mutable struct DatasetRecord{K <: _StatusKind}
    h5_dataset::HDF5.Dataset
    storage_type::DataType
    status_dim::Int
    expected::Vector{Int}
    status::_StatusArray
end

function _decode_status(where_::AbstractString, codes::AbstractVector{UInt8})
    known = instances(PartStatus.Value)
    p = findfirst(code -> !any(s -> UInt8(s) == code, known), codes)
    if !isnothing(p)
        throw(
            ArgumentError(
                "$where_: status code $(codes[p]) at position $p is not a PartStatus code",
            ),
        )
    end
    return PartStatus.Value[PartStatus.Value(code) for code in codes]
end

const _MAX_LISTED_POSITIONS = 5

# `statuses[i]` is the status of `positions[i]`.
function _status_listing(
    positions::AbstractVector{Int},
    statuses::AbstractVector{PartStatus.Value},
)
    n = min(length(positions), _MAX_LISTED_POSITIONS)
    listing = join(("$(positions[i]) ($(statuses[i]))" for i in 1:n), ", ")
    if length(positions) > n
        return "$listing and $(length(positions) - n) more"
    end
    return listing
end
