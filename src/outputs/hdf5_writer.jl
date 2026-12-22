"""
Supertype of the per-axis data that a producer gives for an axis and `read_axis_data` returns.
"""
abstract type AbstractAxisData end

"""
Per-axis data, in Julia order. A producer gives it for component axes only. For a component
axis, `labels` and `ids` have size `(ncols, N)`. HDF5 stores them in C order as
`[N, ncols]`. `read_axis_data` returns the
stored `timestamps` of a time or execution axis in it.
"""
struct AxisData <: AbstractAxisData
    ids::Matrix{Int64}
    labels::Matrix{String}
    timestamps::Vector{Dates.DateTime}
end

"Return an empty `AxisData`, for axes that store no data."
function AxisData()
    return AxisData(zeros(Int64, 0, 0), Matrix{String}(undef, 0, 0), Dates.DateTime[])
end

"""
Return the `AxisData` of a component axis with the given ids and labels. Both have size
`(ncols, N)`: one row per column of the axis and one entry per axis row. Throw `ArgumentError` when
their sizes differ.
"""
function AxisData(ids::Matrix{Int64}, labels::Matrix{String})
    if size(ids) != size(labels)
        throw(
            ArgumentError(
                "ids have size $(size(ids)) and labels have size $(size(labels)); both must be (ncols, N)",
            ),
        )
    end
    return AxisData(ids, labels, Dates.DateTime[])
end

"Return the `AxisData` of a time or execution axis with the given timestamps."
function AxisData(timestamps::Vector{Dates.DateTime})
    return AxisData(zeros(Int64, 0, 0), Matrix{String}(undef, 0, 0), timestamps)
end

"Return the ids of the `AxisData`."
get_ids(data::AxisData) = data.ids

"Return the labels of the `AxisData`."
get_labels(data::AxisData) = data.labels

"Return the timestamps of the `AxisData`."
get_timestamps(data::AxisData) = data.timestamps

"""
Per-axis data of an aggregate axis: one label per row and the members of each row. Row `k`
has the members `member_ids[member_offsets[k] + 1:member_offsets[k + 1]]`, with the entity
type names in `member_types` at the same positions. `member_offsets` has one more entry than
`labels`, starts at 0, and increases strictly, because every row has a member. A row names
each member id once; two rows may share a member. Every label is non-empty and no two rows
have the same label, because readers use the labels as column names. Throw `ArgumentError`
that names the rows when the data breaks one of these rules.
"""
struct AggregateAxisData <: AbstractAxisData
    labels::Vector{String}
    member_ids::Vector{Int64}
    member_offsets::Vector{Int64}
    member_types::Vector{String}

    function AggregateAxisData(
        labels::Vector{String},
        member_ids::Vector{Int64},
        member_offsets::Vector{Int64},
        member_types::Vector{String},
    )
        _check_aggregate_rows(labels, member_ids, member_offsets, member_types)
        return new(labels, member_ids, member_offsets, member_types)
    end
end

# The rules of `AggregateAxisData`. The constructor checks them, and the writer checks them
# again, because the vectors stay writable after construction.
function _check_aggregate_rows(
    labels::Vector{String},
    member_ids::Vector{Int64},
    member_offsets::Vector{Int64},
    member_types::Vector{String},
)
    n = length(labels)
    if length(member_offsets) != n + 1
        throw(
            ArgumentError(
                "member_offsets has $(length(member_offsets)) entries, expected $(n + 1) for $n labels",
            ),
        )
    end
    if !iszero(first(member_offsets))
        throw(
            ArgumentError(
                "the first member offset is $(first(member_offsets)), expected 0",
            ),
        )
    end
    for k in 1:n
        if member_offsets[k + 1] <= member_offsets[k]
            throw(
                ArgumentError(
                    "member offsets must be strictly increasing: row $k (label $(labels[k])) has no members, offsets $(member_offsets[k]) and $(member_offsets[k + 1])",
                ),
            )
        end
    end
    if last(member_offsets) != length(member_ids) ||
       length(member_ids) != length(member_types)
        throw(
            ArgumentError(
                "the last member offset is $(last(member_offsets)) with $(length(member_ids)) member ids and $(length(member_types)) member types; all three must be equal",
            ),
        )
    end
    seen = Set{Int64}()
    for k in 1:n
        empty!(seen)
        for id in view(member_ids, (member_offsets[k] + 1):member_offsets[k + 1])
            if id in seen
                throw(
                    ArgumentError(
                        "row $k (label $(labels[k])) repeats member id $id",
                    ),
                )
            end
            push!(seen, id)
        end
    end
    row_of_label = Dict{String, Int}()
    sizehint!(row_of_label, n)
    for (k, label) in enumerate(labels)
        if isempty(label)
            throw(ArgumentError("row $k has an empty label"))
        end
        if haskey(row_of_label, label)
            throw(
                ArgumentError(
                    "rows $(row_of_label[label]) and $k have the same label \"$label\"",
                ),
            )
        end
        row_of_label[label] = k
    end
    return
end

"""
Return the `AggregateAxisData` of an aggregate axis from one label, one vector of member ids,
and one vector of member type names for each row. Throw `ArgumentError` when a row has no
member, has different numbers of ids and types, or breaks another rule of
`AggregateAxisData`.
"""
function AggregateAxisData(
    labels::Vector{String},
    members::Vector{Vector{Int64}},
    member_types::Vector{Vector{String}},
)
    if length(members) != length(labels) || length(member_types) != length(labels)
        throw(
            ArgumentError(
                "$(length(labels)) labels, $(length(members)) member id vectors, and $(length(member_types)) member type vectors; all three must be equal",
            ),
        )
    end
    for k in eachindex(labels)
        if length(members[k]) != length(member_types[k])
            throw(
                ArgumentError(
                    "row $k (label $(labels[k])) has $(length(members[k])) ids and $(length(member_types[k])) types",
                ),
            )
        end
    end
    offsets = Vector{Int64}(undef, length(labels) + 1)
    offsets[1] = 0
    for k in eachindex(members)
        offsets[k + 1] = offsets[k] + length(members[k])
    end
    member_ids = Vector{Int64}(undef, last(offsets))
    flat_types = Vector{String}(undef, last(offsets))
    for k in eachindex(members)
        copyto!(member_ids, offsets[k] + 1, members[k], 1, length(members[k]))
        copyto!(flat_types, offsets[k] + 1, member_types[k], 1, length(member_types[k]))
    end
    return AggregateAxisData(labels, member_ids, offsets, flat_types)
end

"Return the labels of the `AggregateAxisData`."
get_labels(data::AggregateAxisData) = data.labels

"Return a view of the member ids of row `row` of the `AggregateAxisData`."
function get_member_ids(data::AggregateAxisData, row::Int)
    return view(data.member_ids, _member_range(data, row))
end

"Return a view of the member type names of row `row` of the `AggregateAxisData`."
function get_member_types(data::AggregateAxisData, row::Int)
    return view(data.member_types, _member_range(data, row))
end

function _member_range(data::AggregateAxisData, row::Int)
    return (data.member_offsets[row] + 1):data.member_offsets[row + 1]
end

"Writer of an artifact. It holds an `OutputsDocument`. Use `open_outputs_writer` to create one."
mutable struct OutputsWriter
    dir::String
    document::OutputsDocument
    file::HDF5.File
    datasets::Dict{Tuple{String, String}, DatasetRecord}
    tables::Dict{Tuple{String, String}, _StatusArray}
    # Only the datasets that `write_rows!` or `mark_skipped!` buffered rows for have an entry.
    row_buffers::Dict{Tuple{String, String}, _RowBuffer}
    attachments_written::Set{Tuple{String, String}}
    # Hash of the encoded document at open. A copy would double the manifest memory.
    fingerprint::UInt64
end

"""
Write the bundle of `obj` into `dir`, which is absent or empty. Create `dir` when it is absent
and throw when it holds anything. Packages that own systems implement it.
"""
function write_system_bundle(obj, ::AbstractString)
    throw(ArgumentError("no bundle writer for $(typeof(obj))"))
end

"Return the epoch milliseconds of each timestamp."
function timestamps_epoch_ms(ts::Vector{Dates.DateTime})
    return Int64[Dates.value(t - Dates.DateTime(1970)) for t in ts]
end

function _check_axis_set(doc::OutputsDocument, axis_data)
    for (model_name, name) in keys(axis_data)
        model = _find_model(doc, model_name)
        if !_has_axis(model, name)
            throw(
                ArgumentError("model $model_name: axis data name \"$name\" names no axis"),
            )
        end
        if !takes_axis_data(_find_axis(model, name))
            throw(
                ArgumentError("model $model_name: axis \"$name\" takes no axis data"),
            )
        end
    end
    for model in doc.models, axis in model.axes
        if takes_axis_data(axis)
            model_name = model.name
            name = axis_name(axis)
            if !haskey(axis_data, (model_name, name))
                throw(
                    ArgumentError("model $model_name: no axis data for axis \"$name\""),
                )
            end
            _check_axis_data(model_name, name, axis, axis_data[(model_name, name)])
        end
    end
    return
end

_axis_description(::ComponentAxis) = "a component axis"
_axis_description(::AggregateAxis) = "an aggregate axis"

_axis_data_type(::ComponentAxis) = AxisData
_axis_data_type(::AggregateAxis) = AggregateAxisData

function _check_axis_data(
    model_name::AbstractString,
    name::AbstractString,
    axis::OutputAxis,
    data::AbstractAxisData,
)
    throw(
        ArgumentError(
            "model $model_name: axis \"$name\" is $(_axis_description(axis)) and takes $(_axis_data_type(axis)), got $(typeof(data))",
        ),
    )
end

function _check_axis_data(
    model_name::AbstractString,
    name::AbstractString,
    axis::AggregateAxis,
    data::AggregateAxisData,
)
    try
        _check_aggregate_rows(
            data.labels, data.member_ids, data.member_offsets, data.member_types,
        )
    catch e
        e isa ArgumentError || rethrow()
        throw(ArgumentError("model $model_name: axis \"$name\": $(e.msg)"))
    end
    n = axis_length(axis)
    if length(data.labels) != n
        throw(
            ArgumentError(
                "model $model_name: axis \"$name\" has $(length(data.labels)) labels, expected $n",
            ),
        )
    end
    for (k, type_name) in enumerate(data.member_types)
        if !occursin(_TYPE_NAME_PATTERN, type_name)
            throw(
                ArgumentError(
                    "model $model_name: axis \"$name\" member type $k is \"$type_name\", which is not a type name without parameters",
                ),
            )
        end
    end
    # Building the row keys rejects a row that the axis holds twice.
    _RowKeys(model_name, name, data)
    return
end

function _check_axis_data(
    model_name::AbstractString,
    name::AbstractString,
    axis::ComponentAxis,
    data::AxisData,
)
    n = axis_length(axis)
    nc = length(axis.columns)
    if size(data.labels) != (nc, n)
        throw(
            ArgumentError(
                "model $model_name: axis \"$name\" labels have size $(size(data.labels)), expected $((nc, n))",
            ),
        )
    end
    if size(data.ids) != (nc, n)
        throw(
            ArgumentError(
                "model $model_name: axis \"$name\" ids have size $(size(data.ids)), expected $((nc, n))",
            ),
        )
    end
    # Building the row keys rejects a row that the axis holds twice.
    _RowKeys(model_name, name, data)
    return
end

# The schema's rule for a component type name.
const _TYPE_NAME_PATTERN = r"\A[A-Z][A-Za-z0-9]*\z"

# The rows of a component or aggregate axis as id vectors, in axis order: the ids of a
# component row, the sorted member ids of an aggregate row. `row_of` maps each row to its
# position, because the rows of an axis are distinct.
struct _RowKeys
    rows::Vector{Vector{Int64}}
    row_of::Dict{Vector{Int64}, Int}
end

function _RowKeys(model_name::AbstractString, name::AbstractString, data::AbstractAxisData)
    rows = _row_ids(data)
    row_of = Dict{Vector{Int64}, Int}()
    sizehint!(row_of, length(rows))
    for (row, key) in enumerate(rows)
        if haskey(row_of, key)
            throw(
                ArgumentError(
                    "model $model_name: axis \"$name\" $(_repeated_row_text(data, row_of[key], row))",
                ),
            )
        end
        row_of[key] = row
    end
    return _RowKeys(rows, row_of)
end

_row_ids(data::AxisData) = Vector{Int64}[data.ids[:, i] for i in axes(data.ids, 2)]

function _row_ids(data::AggregateAxisData)
    return Vector{Int64}[
        sort!(collect(get_member_ids(data, i))) for i in eachindex(data.labels)
    ]
end

function _repeated_row_text(data::AxisData, a::Int, b::Int)
    return "rows $a and $b have the same ids $(data.ids[:, a]), labels $(data.labels[:, a]) and $(data.labels[:, b])"
end

function _repeated_row_text(data::AggregateAxisData, a::Int, b::Int)
    members = sort!(collect(get_member_ids(data, a)))
    return "rows $a ($(data.labels[a])) and $b ($(data.labels[b])) have the same member ids $members"
end

function _row_keys!(
    cache::Dict{String, _RowKeys},
    model_name::String,
    axis_data::AbstractDict{String, <:AbstractAxisData},
    name::String,
)
    return get!(cache, name) do
        _RowKeys(model_name, name, axis_data[name])
    end
end

# Look up the rows of the shorter axis in the longer one.
function _shares_row(a::_RowKeys, b::_RowKeys)
    if length(a.rows) > length(b.rows)
        return _shares_row(b, a)
    end
    return any(in(keys(b.row_of)), a.rows)
end

function _shared_row_text(
    name_a::String,
    a::AxisData,
    row_a::Int,
    name_b::String,
    ::AxisData,
    row_b::Int,
)
    return "axis $name_a row $row_a and axis $name_b row $row_b: ids $(a.ids[:, row_a]), labels $(a.labels[:, row_a])"
end

function _shared_row_text(
    name_a::String,
    a::AggregateAxisData,
    row_a::Int,
    name_b::String,
    b::AggregateAxisData,
    row_b::Int,
)
    members = sort!(collect(get_member_ids(a, row_a)))
    return "axis $name_a row $row_a ($(a.labels[row_a])) and axis $name_b row $row_b ($(b.labels[row_b])): member ids $members"
end

# `names_a` and `names_b` are the component and aggregate axes of two datasets that share a
# row at every position. Name the first shared row of each position.
function _shared_rows_error(
    model::OutputsModel,
    dataset_a::OutputDataset,
    dataset_b::OutputDataset,
    names_a::Vector{String},
    names_b::Vector{String},
    cache::Dict{String, _RowKeys},
    axis_data::AbstractDict{String, <:AbstractAxisData},
)
    texts = String[]
    for (name_a, name_b) in zip(names_a, names_b)
        a = cache[name_a]
        b = cache[name_b]
        row_a = findfirst(in(keys(b.row_of)), a.rows)::Int
        row_b = b.row_of[a.rows[row_a]]
        push!(
            texts,
            _shared_row_text(
                name_a, axis_data[name_a], row_a, name_b, axis_data[name_b], row_b,
            ),
        )
    end
    prefix = _same_entry_type_prefix(model, dataset_a, dataset_b)
    return ArgumentError("$prefix and share a row: $(join(texts, "; "))")
end

# The pairs `(x, y)`, `x < y`, of the datasets of one group whose axes share a row at the
# first component or aggregate position, in increasing order. Collecting the datasets that
# hold each row costs one pass over the rows instead of one pass per pair of datasets.
function _first_position_pairs(
    names::Vector{Vector{String}},
    cache::Dict{String, _RowKeys},
    model_name::String,
    axis_data::AbstractDict{String, <:AbstractAxisData},
)
    first_holder = Dict{Vector{Int64}, Int}()
    # Only the rows that two or more datasets hold get a vector of holders.
    holders = Dict{Vector{Int64}, Vector{Int}}()
    for x in eachindex(names)
        for key in _row_keys!(cache, model_name, axis_data, first(names[x])).rows
            if haskey(first_holder, key)
                push!(get!(() -> [first_holder[key]], holders, key), x)
            else
                first_holder[key] = x
            end
        end
    end
    pairs = Set{Tuple{Int, Int}}()
    for xs in values(holders), i in eachindex(xs), j in (i + 1):lastindex(xs)
        push!(pairs, (xs[i], xs[j]))
    end
    return sort!(collect(pairs))
end

# The same-entry-type rule with axis data: two datasets of one group fail when their axes
# share a row at every component or aggregate position. `axis_data` maps each component and
# aggregate axis name of `model` to its data. Each axis builds its row keys once, for every
# dataset that uses it.
function _check_shared_rows(
    model::OutputsModel,
    axis_data::AbstractDict{String, <:AbstractAxisData},
)
    by_name = _axes_by_name(model)
    cache = Dict{String, _RowKeys}()
    for group in _same_entry_type_groups(model, by_name)
        names = [
            String[
                axis_name(axis) for axis in _entity_axes(by_name, model, model.datasets[i])
            ]
            for i in group
        ]
        # `validate_document` rejects a group with no component or aggregate position.
        @assert_op length(first(names)) > 0
        for (x, y) in _first_position_pairs(names, cache, model.name, axis_data)
            shared = all(
                p -> _shares_row(
                    _row_keys!(cache, model.name, axis_data, names[x][p]),
                    _row_keys!(cache, model.name, axis_data, names[y][p]),
                ),
                2:lastindex(names[x]),
            )
            if shared
                throw(
                    _shared_rows_error(
                        model, model.datasets[group[x]], model.datasets[group[y]],
                        names[x], names[y], cache, axis_data,
                    ),
                )
            end
        end
    end
    return
end

_write_axis!(::HDF5.Group, ::HorizonAxis, _, _) = nothing

function _write_axis!(g::HDF5.Group, axis::LabelAxis, _, _)
    g["labels"] = axis.labels
    return
end

function _write_axis!(g::HDF5.Group, axis::ComponentAxis, axis_data, model_axis)
    data = axis_data[model_axis]
    g["ids"] = data.ids
    g["labels"] = data.labels
    return
end

function _write_axis!(g::HDF5.Group, axis::AggregateAxis, axis_data, model_axis)
    data = axis_data[model_axis]
    g["labels"] = data.labels
    g["member_ids"] = data.member_ids
    g["member_offsets"] = data.member_offsets
    g["member_types"] = data.member_types
    return
end

function _write_axis!(g::HDF5.Group, axis::Union{TimeAxis, ExecutionAxis}, _, _)
    g["timestamps"] = timestamps_epoch_ms(axis_timestamps(axis))
    return
end

# Create the status array at `path` with every code UNWRITTEN. Nothing is written: HDF5 reads
# the fill value from a dataset without storage.
function _create_status!(f::HDF5.File, path::String, n::Int)
    h5 = HDF5.create_dataset(
        f, path, HDF5.datatype(UInt8), HDF5.dataspace((n,));
        fill_value = UInt8(PartStatus.UNWRITTEN),
    )
    return _StatusArray(h5, fill(UInt8(PartStatus.UNWRITTEN), n))
end

function _dataset_record(
    h5_dataset::HDF5.Dataset,
    model::OutputsModel,
    dataset::OutputDataset,
    status::_StatusArray,
)
    kind = _status_kind(model, dataset)
    status_dim = 0
    expected = collect(Int, size(h5_dataset))
    if has_status_axis(dataset)
        status_dim = findfirst(==(get_status_axis(dataset)), reverse(dataset.axes))::Int
        deleteat!(expected, status_dim)
    end
    return DatasetRecord{typeof(kind)}(
        h5_dataset, _DTYPES[get_dtype(dataset)][1], status_dim, expected, status,
    )
end

function _create_dataset!(
    f::HDF5.File,
    model_name::String,
    dataset::OutputDataset,
    model::OutputsModel,
)
    T = _DTYPES[get_dtype(dataset)][1]
    dims = _dataset_dims(_dataset_axes(model, dataset))
    # The schema accepts only `shuffle` and `deflate:L` names.
    filters = HDF5.Filters.Filter[]
    for filter_name in get_filters(dataset)
        if filter_name == "shuffle"
            push!(filters, HDF5.Filters.Shuffle())
        else
            # The schema accepts `deflate:1` to `deflate:9`.
            level = parse(Int, filter_name[(length("deflate:") + 1):end])
            push!(filters, HDF5.Filters.Deflate(level))
        end
    end
    h5_dataset = HDF5.create_dataset(
        f, dataset_path(model_name, dataset), HDF5.datatype(T),
        HDF5.dataspace(Tuple(dims));
        chunk = Tuple(reverse(dataset.chunks)),
        fill_value = _parse_fill(T, get_fill_value(dataset)),
        filters,
    )
    status = _create_status!(
        f, _dataset_status_path(model_name, dataset.name),
        _status_length(model, dataset),
    )
    return _dataset_record(h5_dataset, model, dataset, status)
end

_initialize_column!(::HDF5.Dataset, ::DataType, ::Int) = nothing

# HDF5.jl cannot read a string that was never written.
function _initialize_column!(h5_column::HDF5.Dataset, ::Type{String}, n::Int)
    h5_column[:] = fill("", n)
    return
end

# Close the file while an error propagates. A failure to close must not replace that error.
function _close_after_error(f::HDF5.File, path::String)
    try
        close(f)
    catch e
        @warn "could not close the outputs HDF5 file $path after an error" exception =
            (e, catch_backtrace())
    end
    return
end

# Create the file and close it again when populating fails.
function _create_h5(
    path::String,
    doc::OutputsDocument,
    axis_data,
)
    f = HDF5.h5open(path, "w")
    try
        records = Dict{Tuple{String, String}, DatasetRecord}()
        tables = Dict{Tuple{String, String}, _StatusArray}()
        for model in doc.models
            model_name = model.name
            for axis in model.axes
                g = HDF5.create_group(f, axis_group(model_name, axis))
                _write_axis!(g, axis, axis_data, (model_name, axis_name(axis)))
            end
            for dataset in model.datasets
                records[(model_name, dataset.name)] =
                    _create_dataset!(f, model_name, dataset, model)
            end
            for table in get_tables(model)
                g = HDF5.create_group(f, table_group(model_name, table))
                for column in table.columns
                    T = _column_storage_type(get_dtype(column))
                    h5_column = HDF5.create_dataset(
                        g,
                        column.name,
                        HDF5.datatype(T),
                        HDF5.dataspace((table.length,)),
                    )
                    _initialize_column!(h5_column, T, table.length)
                end
                tables[(model_name, table.name)] = _create_status!(
                    f, _table_status_path(model_name, table.name), table.length,
                )
            end
        end
        return f, records, tables
    catch
        _close_after_error(f, path)
        rethrow()
    end
end

"""
    open_outputs_writer(dir, doc; axis_data, check) -> OutputsWriter

Validate `doc`, call `check` on its JSON form, create `dir`, write `outputs.json` with status `RUNNING`, and create
`outputs.h5` with every axis, dataset, and table of `doc` and the status array of each dataset
and table, with every part `UNWRITTEN` (see [`PartStatus`](@ref)). `axis_data` is keyed by
`(model_name, axis_name)`. It has one entry for each axis where `takes_axis_data` is `true`
and no other entry. The writer stores the timestamps of a time or execution axis from the
axis itself. A component row is its tuple of ids, an aggregate row the set of its member
ids. Throw `ArgumentError` when `dir` already holds `outputs.json` or `outputs.h5`, when a
component or aggregate axis holds one row twice, or when two datasets with the same entry
type, qualifiers, and [`axis_signature`](@ref) share a row: their axes share a row at every
component or aggregate position. The error names the model, the axes, the rows, and their ids
and labels; for two datasets, it names both datasets and the first shared row.
The writer does not copy `doc`. Do not change `doc` until `finalize!`:
`finalize!` with `SUCCESSFULLY_FINALIZED` throws `ArgumentError` when `doc` changed.

`check` is a function that takes the JSON form of `doc` (a `Dict{String, Any}`). IS calls it
after `validate_document` and before it creates any file. `check` throws to reject the
document. The default does nothing.
"""
function open_outputs_writer(
    dir::AbstractString,
    doc::OutputsDocument;
    axis_data::AbstractDict{Tuple{String, String}, <:AbstractAxisData},
    check::Function = _no_document_check,
)
    validate_document(doc)
    check(_document_json(doc))
    _check_axis_set(doc, axis_data)
    for model in doc.models
        model_axis_data = Dict{String, AbstractAxisData}(
            name => data for ((model_name, name), data) in axis_data if
            model_name == model.name
        )
        _check_shared_rows(model, model_axis_data)
    end
    for name in _ARTIFACT_FILE_NAMES
        path = joinpath(dir, name)
        if ispath(path)
            throw(ArgumentError("outputs file $path already exists"))
        end
    end
    mkpath(dir)
    json_path = joinpath(dir, _JSON_FILE_NAME)
    h5_path = joinpath(dir, _H5_FILE_NAME)
    try
        running = with_status(doc, Simulation.RunStatus.RUNNING)
        write_outputs_document(json_path, running)
        f, records, tables = _create_h5(h5_path, doc, axis_data)
        return OutputsWriter(
            String(dir),
            running,
            f,
            records,
            tables,
            Dict{Tuple{String, String}, _RowBuffer}(),
            Set{Tuple{String, String}}(),
            hash(_encode_document(running)),
        )
    catch
        rm(h5_path; force = true)
        rm(json_path; force = true)
        rethrow()
    end
end

function _is_running(doc::OutputsDocument)
    return doc.status == Simulation.RunStatus.RUNNING
end

function _check_running(w::OutputsWriter)
    if !_is_running(w.document) || !isopen(w.file)
        throw(ArgumentError("outputs writer for $(w.dir) is not running"))
    end
    return
end

function _record(
    w::OutputsWriter,
    model_name::AbstractString,
    dataset_name::AbstractString,
)
    record_key = (String(model_name), String(dataset_name))
    if !haskey(w.datasets, record_key)
        throw(ArgumentError("model $model_name: no dataset $dataset_name"))
    end
    return w.datasets[record_key]
end

# Index of `positions` of the status axis in the HDF5 dataset, whole in every other dimension.
function _status_index(record::DatasetRecord, positions::Union{Int, UnitRange{Int}})
    idx = Any[Colon() for _ in 1:ndims(record.h5_dataset)]
    idx[record.status_dim] = positions
    return idx
end

"""
    write_execution!(w, model_name, dataset_name, values, execution_index)

Write `values` (Julia order, every axis except `execution`) into slice `execution_index`
of the dataset with the name `dataset_name`, and set the status of that execution to
`WRITTEN`. Throw `ArgumentError` when the execution is `SKIPPED`.
"""
function write_execution!(
    w::OutputsWriter,
    model_name::AbstractString,
    dataset_name::AbstractString,
    values::AbstractArray,
    execution_index::Int,
)
    _check_running(w)
    record = _record(w, model_name, dataset_name)
    _write_execution!(record, model_name, dataset_name, values, execution_index)
    return
end

function _write_execution!(
    ::DatasetRecord,
    model_name::AbstractString,
    dataset_name::AbstractString,
    ::AbstractArray,
    ::Int,
)
    throw(
        ArgumentError("model $model_name: dataset $dataset_name has no execution axis"),
    )
end

function _write_execution!(
    record::DatasetRecord{_ExecutionStatus},
    model_name::AbstractString,
    dataset_name::AbstractString,
    values::AbstractArray,
    execution_index::Int,
)
    count = length(record.status.codes)
    if !(1 <= execution_index <= count)
        throw(
            ArgumentError(
                "model $model_name: dataset $dataset_name execution_index $execution_index is outside 1:$count",
            ),
        )
    end
    if record.status.codes[execution_index] == UInt8(PartStatus.SKIPPED)
        throw(
            ArgumentError(
                "model $model_name: dataset $dataset_name execution $execution_index is SKIPPED",
            ),
        )
    end
    _check_values_size(model_name, dataset_name, values, Tuple(record.expected))
    record.h5_dataset[_status_index(record, execution_index)...] =
        convert(Array{record.storage_type}, values)
    _set_status!(record.status, execution_index:execution_index, PartStatus.WRITTEN)
    return
end

"""
    write_values!(w, model_name, dataset_name, values)

Write the whole dataset with the name `dataset_name`, and set the status of every part to
`WRITTEN`. The size of `values` must equal the dataset size. Throw `ArgumentError` when a
position is `SKIPPED` or rows wait in the row buffer.
"""
function write_values!(
    w::OutputsWriter,
    model_name::AbstractString,
    dataset_name::AbstractString,
    values::AbstractArray,
)
    _check_running(w)
    record = _record(w, model_name, dataset_name)
    _check_values_size(model_name, dataset_name, values, size(record.h5_dataset))
    key = (String(model_name), String(dataset_name))
    rows_wait = haskey(w.row_buffers, key) && _has_rows(w.row_buffers[key])
    if rows_wait || UInt8(PartStatus.SKIPPED) in record.status.codes
        throw(
            ArgumentError(
                "model $model_name: dataset $dataset_name has SKIPPED positions or rows waiting in the row buffer; write_values! cannot overwrite them",
            ),
        )
    end
    record.h5_dataset[axes(values)...] = convert(Array{record.storage_type}, values)
    n = length(record.status.codes)
    _set_status!(record.status, 1:n, PartStatus.WRITTEN)
    if haskey(w.row_buffers, key)
        w.row_buffers[key].next_position = n + 1
    end
    return
end

# The row buffer of the dataset, allocated on first use. It continues after the last row that
# the status array holds as written or skipped.
function _row_buffer(
    w::OutputsWriter,
    key::Tuple{String, String},
    record::DatasetRecord{_TimeStatus},
)
    return get!(w.row_buffers, key) do
        model_name, dataset_name = key
        dataset = _find_dataset(_find_model(w.document, model_name), dataset_name)
        last_done = findlast(!=(UInt8(PartStatus.UNWRITTEN)), record.status.codes)
        _RowBuffer(
            size(record.h5_dataset),
            record.status_dim,
            reverse(dataset.chunks)[record.status_dim],
            _parse_fill(record.storage_type, get_fill_value(dataset)),
            something(last_done, 0) + 1,
        )
    end
end

# `what` names the selection in the error.
function _check_range(what::String, selected::UnitRange{Int}, n::Int)
    if isempty(selected) || first(selected) < 1 || last(selected) > n
        throw(ArgumentError("$what $selected are outside 1:$n"))
    end
    return
end

function _check_ascending(
    buffer::_RowBuffer,
    model_name::AbstractString,
    dataset_name::AbstractString,
    rows::UnitRange{Int},
)
    if first(rows) < buffer.next_position
        throw(
            ArgumentError(
                "model $model_name: dataset $dataset_name rows $rows are not after the rows already written or skipped (next free row $(buffer.next_position))",
            ),
        )
    end
    return
end

"""
    write_rows!(w, model_name, dataset_name, values, rows)

Write `values` (Julia order, every axis of the dataset) into `rows` of a dataset whose
`status_axis` is a time axis. Successive calls must give ascending rows that do not overlap; a
gap stays `UNWRITTEN`. The rows wait in a buffer. A chunk reaches HDF5, and its rows become
`WRITTEN`, when its last row is written, when a later chunk starts, or at `close` or
`finalize!`. `flush` leaves buffered rows `UNWRITTEN`. Throw `ArgumentError` when the dataset
has no time status axis, when `rows` start before the next free row, or when `rows` or the size
of `values` do not fit.
"""
function write_rows!(
    w::OutputsWriter,
    model_name::AbstractString,
    dataset_name::AbstractString,
    values::AbstractArray,
    rows::UnitRange{Int},
)
    _check_running(w)
    record = _record(w, model_name, dataset_name)
    _write_rows!(w, record, model_name, dataset_name, values, rows)
    return
end

function _write_rows!(
    ::OutputsWriter,
    ::DatasetRecord,
    model_name::AbstractString,
    dataset_name::AbstractString,
    ::AbstractArray,
    ::UnitRange{Int},
)
    throw(
        ArgumentError(
            "model $model_name: dataset $dataset_name has no time status axis; write_rows! writes datasets whose status_axis is a time axis",
        ),
    )
end

function _write_rows!(
    w::OutputsWriter,
    record::DatasetRecord{_TimeStatus},
    model_name::AbstractString,
    dataset_name::AbstractString,
    values::AbstractArray,
    rows::UnitRange{Int},
)
    _check_range(
        "model $model_name: dataset $dataset_name rows", rows, length(record.status.codes),
    )
    buffer = _row_buffer(w, (String(model_name), String(dataset_name)), record)
    _check_ascending(buffer, model_name, dataset_name, rows)
    expected = insert!(copy(record.expected), record.status_dim, length(rows))
    _check_values_size(model_name, dataset_name, values, Tuple(expected))
    # Converting first makes a value that does not fit the storage type fail before the buffer
    # changes.
    _buffer!(record, buffer, rows, convert(Array{record.storage_type}, values))
    return
end

"""
    mark_skipped!(w, model_name, positions)

Set the status of `positions` to `SKIPPED` in every dataset of the model whose `status_axis`
is the run axis of the model: its execution axis, or its time axis when it has no execution
axis. The skipped parts keep the fill value. Other datasets do not change. Table rows are
never skipped: a failed solve writes its stats row. On a time axis, the skipped rows follow
the ascending rule and the buffering of [`write_rows!`](@ref).

Throw `ArgumentError`, before any change, when `positions` is empty or outside the run axis,
when an execution is not `UNWRITTEN`, or when a row is not after the rows already written or
skipped.
"""
function mark_skipped!(
    w::OutputsWriter,
    model_name::AbstractString,
    positions::UnitRange{Int},
)
    _check_running(w)
    model = _find_model(w.document, model_name)
    run_axis = _run_axis(model)
    _check_range("model $model_name: positions", positions, axis_length(run_axis))
    names = String[
        dataset.name for dataset in model.datasets if
        has_status_axis(dataset) && get_status_axis(dataset) == axis_name(run_axis)
    ]
    for name in names
        _check_skip(w, _record(w, model_name, name), model_name, name, positions)
    end
    for name in names
        _skip!(w, _record(w, model_name, name), model_name, name, positions)
    end
    return
end

function _check_skip(
    ::OutputsWriter,
    record::DatasetRecord{_ExecutionStatus},
    model_name::AbstractString,
    dataset_name::String,
    positions::UnitRange{Int},
)
    codes = record.status.codes
    taken = filter(p -> codes[p] != UInt8(PartStatus.UNWRITTEN), positions)
    if !isempty(taken)
        listing = _status_listing(taken, PartStatus.Value.(codes[taken]))
        throw(
            ArgumentError(
                "model $model_name: dataset $dataset_name positions $listing are not UNWRITTEN; mark_skipped! takes UNWRITTEN positions only",
            ),
        )
    end
    return
end

function _check_skip(
    w::OutputsWriter,
    record::DatasetRecord{_TimeStatus},
    model_name::AbstractString,
    dataset_name::String,
    positions::UnitRange{Int},
)
    buffer = _row_buffer(w, (String(model_name), dataset_name), record)
    _check_ascending(buffer, model_name, dataset_name, positions)
    return
end

function _skip!(
    ::OutputsWriter,
    record::DatasetRecord{_ExecutionStatus},
    ::AbstractString,
    ::String,
    positions::UnitRange{Int},
)
    _set_status!(record.status, positions, PartStatus.SKIPPED)
    return
end

function _skip!(
    w::OutputsWriter,
    record::DatasetRecord{_TimeStatus},
    model_name::AbstractString,
    dataset_name::String,
    positions::UnitRange{Int},
)
    buffer = _row_buffer(w, (String(model_name), dataset_name), record)
    _buffer!(record, buffer, positions, _SkippedRows())
    return
end

function _spill_all!(w::OutputsWriter)
    for (key, buffer) in w.row_buffers
        _spill!(w.datasets[key], buffer)
    end
    return
end

"""
    write_table!(w, model_name, table_name, columns::NamedTuple)

Write one vector per column of the table, and set the status of every row to `WRITTEN`. Every
vector has the table `length`.
"""
function write_table!(
    w::OutputsWriter,
    model_name::AbstractString,
    table_name::AbstractString,
    columns::NamedTuple,
)
    _check_running(w)
    table = _find_table(w.document, model_name, table_name)
    _check_columns(model_name, table, columns)
    _write_columns!(w, model_name, table, columns, 1:(table.length))
    return
end

"""
    write_table_rows!(w, model_name, table_name, columns::NamedTuple, rows)

Write `rows` of the table and set their status to `WRITTEN`. `columns` holds one vector of
length `length(rows)` for each declared column. The rows go to HDF5 without a buffer, in any
order, and a later call may overwrite them. Throw `ArgumentError`, before any write, when the
columns differ from the document, or when `rows` or the length of a column do not fit.
"""
function write_table_rows!(
    w::OutputsWriter,
    model_name::AbstractString,
    table_name::AbstractString,
    columns::NamedTuple,
    rows::UnitRange{Int},
)
    _check_running(w)
    table = _find_table(w.document, model_name, table_name)
    _check_columns(model_name, table, columns)
    _check_range("model $model_name: table $table_name rows", rows, table.length)
    _write_columns!(w, model_name, table, columns, rows)
    return
end

function _check_columns(
    model_name::AbstractString,
    table::OutputTable,
    columns::NamedTuple,
)
    if Set(keys(columns)) != Set(Symbol(column.name) for column in table.columns)
        throw(
            ArgumentError(
                "model $model_name: table $(table.name) columns $(collect(keys(columns))) differ from the document",
            ),
        )
    end
    return
end

function _write_columns!(
    w::OutputsWriter,
    model_name::AbstractString,
    table::OutputTable,
    columns::NamedTuple,
    rows::UnitRange{Int},
)
    for column in table.columns
        n = length(columns[Symbol(column.name)])
        if n != length(rows)
            throw(
                ArgumentError(
                    "model $model_name: table $(table.name) column $(column.name) has length $n, expected $(length(rows))",
                ),
            )
        end
    end
    for column in table.columns
        w.file[string(table_group(model_name, table), "/", column.name)][rows] = convert(
            Array{_column_storage_type(get_dtype(column))},
            columns[Symbol(column.name)],
        )
    end
    _set_status!(w.tables[(String(model_name), table.name)], rows, PartStatus.WRITTEN)
    return
end

"""
    write_attachment!(f, w, model_name, attachment_name)

Create the HDF5 group of a declared attachment and call `f(group)` to fill it. IS does not
read or check the group contents. An error in `f` deletes the group and propagates. The
attachment is then unwritten, and a later call can write it.
Throws `ArgumentError` when the attachment is not declared or is already written.
"""
function write_attachment!(
    f::Function,
    w::OutputsWriter,
    model_name::AbstractString,
    attachment_name::AbstractString,
)
    _check_running(w)
    get_attachment(_find_model(w.document, model_name), attachment_name)
    key = (String(model_name), String(attachment_name))
    if key in w.attachments_written
        throw(
            ArgumentError(
                "model $model_name: attachment $attachment_name is already written",
            ),
        )
    end
    path = attachment_path(model_name, attachment_name)
    group = HDF5.create_group(w.file, path)
    try
        f(group)
    catch
        close(group)
        HDF5.delete_object(w.file, path)
        rethrow()
    end
    close(group)
    push!(w.attachments_written, key)
    return
end

function _write_statuses!(w::OutputsWriter)
    for record in values(w.datasets)
        _write_status!(record.status)
    end
    for status in values(w.tables)
        _write_status!(status)
    end
    return
end

# Write the status arrays, then close the HDF5 handles and the file.
function _close_file!(w::OutputsWriter)
    _write_statuses!(w)
    for record in values(w.datasets)
        close(record.h5_dataset)
        close(record.status.h5)
    end
    for status in values(w.tables)
        close(status.h5)
    end
    close(w.file)
    return
end

"""
Write the status arrays exactly as HDF5 holds the data, then flush the HDF5 file to disk.
Producers call it once per execution, so readers see the values written so far and which
parts are `WRITTEN`. Rows that wait in a row buffer stay `UNWRITTEN`. The writer must have
status `RUNNING`.
"""
function Base.flush(w::OutputsWriter)
    _check_running(w)
    _write_statuses!(w)
    flush(w.file)
    return
end

function _positions_summary(positions::Vector{Int})
    n = _MAX_LISTED_POSITIONS
    if length(positions) <= n
        return string(positions)
    end
    return string(positions[1:n], " and ", length(positions) - n, " more")
end

# What the UNWRITTEN `positions` of a dataset or table mean. `positions` is not empty.
_unwritten_text(::DatasetRecord{_SingleStatus}, ::Vector{Int}) = "was never written"

_unwritten_text(::DatasetRecord{_ExecutionStatus}, positions::Vector{Int}) =
    "lacks executions $(_positions_summary(positions))"

_unwritten_text(record::DatasetRecord{_TimeStatus}, positions::Vector{Int}) =
    _unwritten_text(record.status, positions)

function _unwritten_text(rows::_StatusArray, positions::Vector{Int})
    if length(positions) == length(rows.codes)
        return "was never written"
    end
    return "lacks rows $(_positions_summary(positions))"
end

# One message per declared dataset, table or attachment that has an UNWRITTEN part.
function _unwritten(w::OutputsWriter)
    missing_ = String[]
    for ((model_name, name), record) in w.datasets
        positions = _positions_with(record.status, PartStatus.UNWRITTEN)
        if !isempty(positions)
            text = _unwritten_text(record, positions)
            push!(missing_, "model $model_name: dataset $name $text")
        end
    end
    for ((model_name, name), status) in w.tables
        positions = _positions_with(status, PartStatus.UNWRITTEN)
        if !isempty(positions)
            text = _unwritten_text(status, positions)
            push!(missing_, "model $model_name: table $name $text")
        end
    end
    for model in w.document.models, attachment in get_attachments(model)
        model_name = model.name
        if !((model_name, attachment.name) in w.attachments_written)
            push!(
                missing_,
                "model $model_name: attachment $(attachment.name) was never written",
            )
        end
    end
    return sort!(missing_)
end

"""
    finalize!(w; status)

Write the buffered rows and the status arrays and close the HDF5 file, then rewrite
`outputs.json` with `status` and the current time.
`status` is `SUCCESSFULLY_FINALIZED` or `FAILED`. The writer must have status `RUNNING`.
`SUCCESSFULLY_FINALIZED` accepts a dataset position that is `WRITTEN` or `SKIPPED` and requires
every table row `WRITTEN`. It throws `ArgumentError` when a part of a declared dataset or table
is `UNWRITTEN`, a declared attachment was never written, a declared system bundle directory does
not exist, or the document changed after `open_outputs_writer`. The writer keeps status
`RUNNING` then, and `finalize!` with `FAILED` stays possible.
On a closed writer, `FAILED` rewrites `outputs.json` only, and `SUCCESSFULLY_FINALIZED` throws
`ArgumentError`: reopen the artifact with [`reopen_outputs_writer`](@ref) first.
When the JSON write fails, the writer keeps status `RUNNING` and its HDF5 file is closed, so the
rules of a closed writer apply to the next `finalize!`.
"""
function finalize!(w::OutputsWriter; status::Simulation.RunStatus.Value)
    if !_is_running(w.document)
        throw(ArgumentError("outputs writer for $(w.dir) is finalized"))
    end
    if !(
        status in (
            Simulation.RunStatus.SUCCESSFULLY_FINALIZED,
            Simulation.RunStatus.FAILED,
        )
    )
        throw(
            ArgumentError(
                "finalize! accepts SUCCESSFULLY_FINALIZED or FAILED, got $status",
            ),
        )
    end
    if status == Simulation.RunStatus.SUCCESSFULLY_FINALIZED
        if !isopen(w.file)
            throw(
                ArgumentError(
                    "outputs writer for $(w.dir) is closed; reopen it with reopen_outputs_writer before finalize! with SUCCESSFULLY_FINALIZED",
                ),
            )
        end
        if hash(_encode_document(w.document)) != w.fingerprint
            throw(
                ArgumentError(
                    "outputs writer for $(w.dir): the document changed after open_outputs_writer, so outputs.json would not match outputs.h5",
                ),
            )
        end
    end
    if isopen(w.file)
        _spill_all!(w)
    end
    if status == Simulation.RunStatus.SUCCESSFULLY_FINALIZED
        unwritten = _unwritten(w)
        for (uuid, name) in w.document.systems
            if !isdir(joinpath(w.dir, name))
                push!(unwritten, "system $uuid: bundle directory $name does not exist")
            end
        end
        if !isempty(unwritten)
            throw(
                ArgumentError(
                    "outputs writer for $(w.dir) cannot finalize as SUCCESSFULLY_FINALIZED:\n" *
                    join(unwritten, "\n"),
                ),
            )
        end
    end
    if isopen(w.file)
        _close_file!(w)
    end
    stamp = TimeZones.now(TimeZones.tz"UTC")
    doc = with_status(w.document, status; created_at = stamp)
    write_outputs_document(joinpath(w.dir, _JSON_FILE_NAME), doc)
    w.document = doc
    return
end

"""
    abort!(w)

Mark the run `FAILED` when possible and always close the file. A writer that `close` already
closed is marked `FAILED` too. Never throws. Public: the producers of outputs call it when a
write fails.
"""
function abort!(w::OutputsWriter)
    if _is_running(w.document)
        try
            finalize!(w; status = Simulation.RunStatus.FAILED)
        catch e
            @warn "outputs writer for $(w.dir): could not mark the run FAILED; outputs.json keeps the status RUNNING" exception =
                (e, catch_backtrace())
        end
    end
    try
        if isopen(w.file)
            close(w.file)
        end
    catch e
        @warn "outputs writer for $(w.dir): could not close the HDF5 file" exception =
            (e, catch_backtrace())
    end
    return
end

"""
    write_outputs(dir, doc; axis_data, values, tables, systems, check)

One-shot writer. `axis_data` and `check` follow the rules of `open_outputs_writer`. `values`
is keyed by `(model_name, dataset_name)` and `tables` by `(model_name, table_name)`.
`systems` maps a system uuid to an object that implements `write_system_bundle(obj, dir)`.
`write_outputs` creates each bundle directory, empty, before it calls the hook.
Throw `ArgumentError` before any write when a model of `doc` declares an attachment. Use
`open_outputs_writer` and `write_attachment!` for such a document.
"""
function write_outputs(
    dir::AbstractString,
    doc::OutputsDocument;
    axis_data::AbstractDict{Tuple{String, String}, <:AbstractAxisData},
    values::AbstractDict{Tuple{String, String}},
    tables::AbstractDict,
    systems::AbstractDict = Dict{String, Any}(),
    check::Function = _no_document_check,
)
    for model in doc.models, attachment in get_attachments(model)
        throw(
            ArgumentError(
                "model $(model.name): attachment $(attachment.name) cannot be written by " *
                "write_outputs. Use open_outputs_writer and write_attachment!.",
            ),
        )
    end
    for uuid in keys(systems)
        if !haskey(doc.systems, uuid)
            throw(ArgumentError("system $uuid is not in the document systems"))
        end
    end
    w = open_outputs_writer(dir, doc; axis_data = axis_data, check = check)
    try
        for ((model_name, dataset_name), v) in values
            write_values!(w, model_name, dataset_name, v)
        end
        for ((model_name, table_name), cols) in tables
            write_table!(w, model_name, table_name, cols)
        end
        for (uuid, obj) in systems
            bundle = joinpath(dir, doc.systems[uuid])
            mkpath(bundle)
            write_system_bundle(obj, bundle)
        end
        finalize!(w; status = Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    catch
        abort!(w)
        rethrow()
    end
    return
end
