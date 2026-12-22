"""
    close(w::OutputsWriter)

Write the buffered rows and the status arrays and close the HDF5 file. `outputs.json` keeps
status `RUNNING`, so the run can continue in another process through
[`reopen_outputs_writer`](@ref). A second call does nothing.
"""
function Base.close(w::OutputsWriter)
    if !isopen(w.file)
        return
    end
    _spill_all!(w)
    _close_file!(w)
    return
end

# The records of the parts that an earlier writer wrote or skipped, from the status arrays.
function _reopen_records(f::HDF5.File, doc::OutputsDocument)
    records = Dict{Tuple{String, String}, DatasetRecord}()
    tables = Dict{Tuple{String, String}, _StatusArray}()
    attachments = Set{Tuple{String, String}}()
    for model in doc.models
        for dataset in model.datasets
            h5_dataset = f[dataset_path(model.name, dataset)]
            expected = Tuple(_dataset_dims(_dataset_axes(model, dataset)))
            _check_stored(model.name, dataset, h5_dataset, expected)
            records[(model.name, dataset.name)] = _dataset_record(
                h5_dataset, model, dataset, _status_array(f, model, dataset),
            )
        end
        for table in get_tables(model)
            tables[(model.name, table.name)] = _status_array(f, model.name, table)
        end
        # `write_attachment!` deletes the group of a failed call.
        for attachment in get_attachments(model)
            if haskey(f, attachment_path(model.name, attachment.name))
                push!(attachments, (model.name, attachment.name))
            end
        end
    end
    return records, tables, attachments
end

"""
    reopen_outputs_writer(dir; check) -> OutputsWriter

Open the artifact in `dir` to continue a run after `close`.
Only an artifact with status `RUNNING` reopens. Its earlier writer must be closed.

Read and validate `outputs.json`, and call `check` on its JSON form as
[`open_outputs_writer`](@ref) does. Then open `outputs.h5` for writing and rebuild from it which
parts are `WRITTEN` or `SKIPPED` (see [`PartStatus`](@ref)) and which attachments are written.
In a dataset whose `status_axis` is a time axis, [`write_rows!`](@ref) continues after the last
row that is not `UNWRITTEN`.

Throw `ArgumentError` when the status is not `RUNNING`, when a status array is missing, or when
a stored dataset or status array does not fit the document.
"""
function reopen_outputs_writer(dir::AbstractString; check::Function = _no_document_check)
    doc = _read_artifact_document(dir, check)
    if !_is_running(doc)
        throw(
            ArgumentError(
                "artifact $dir has status $(doc.status); reopen_outputs_writer takes a RUNNING artifact only",
            ),
        )
    end
    path = joinpath(dir, _H5_FILE_NAME)
    f = HDF5.h5open(path, "r+")
    try
        _check_status_arrays(f, dir, doc)
        records, tables, attachments = _reopen_records(f, doc)
        return OutputsWriter(
            String(dir),
            doc,
            f,
            records,
            tables,
            Dict{Tuple{String, String}, _RowBuffer}(),
            attachments,
            hash(_encode_document(doc)),
        )
    catch
        _close_after_error(f, path)
        rethrow()
    end
end
