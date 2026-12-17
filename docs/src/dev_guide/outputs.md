# Outputs Artifact

The outputs artifact is a directory with `outputs.json`, `outputs.h5`, and one bundle per serialized system.
Packages that run models write it with `OutputsWriter`, and any package can read it with `OutputsReader`.

## Call diagram

```text
Write
  dataset_descriptor
        |
        v
  OutputsDocument
        |
        v
  open_outputs_writer ..........> validate_document
        |                        write_outputs_document
        |                              |
        |                              v
        |                        to_openapi -> encode
        v
  OutputsWriter
        |
        v
  write_execution! / write_values! / write_table! / write_attachment!
        |
        |  for each execution (optional)
        |-----------------------> flush
        |
        v
  finalize! / abort!
        |
        v
    artifact
        |
        v
Read
  open_outputs_reader ..........> validate_document
        |                        read_outputs_document
        |                              |
        |                              v
        |                        decode -> from_openapi
        v
  OutputsReader
        |------------------------------+
        v                              v
  read_dataset / read_table /     validate_components
  read_axis_data / open_attachment
```

## Glossary

| Term            | Meaning                                                                                                                               |
|:--------------- |:------------------------------------------------------------------------------------------------------------------------------------- |
| artifact        | The directory with `outputs.json`, `outputs.h5`, and the system bundles                                                               |
| document        | The content of `outputs.json`, an `IS.OutputsDocument`                                                                                |
| model           | One `IS.OutputsModel` of the document                                                                                                 |
| model name      | The `name` string of a model                                                                                                          |
| dataset         | One dense array that a model declares                                                                                                 |
| HDF5 dataset    | One node of the HDF5 file                                                                                                             |
| table           | A set of 1-D columns with one length                                                                                                  |
| attachment      | A declared HDF5 group of a model, `/<model name>/attachments/<attachment name>`, that the producer fills and IS does not interpret    |
| dataset name    | The `name` string that identifies a dataset in a model, chosen by the producer                                                        |
| entry type      | The name of the producer's type for the values of a dataset, such as a variable type; for a dual, the constraint type                 |
| qualifiers      | Named string constants of a dataset that tell apart datasets of one entry type on the same rows, such as `bound` = `upper`            |
| annotations     | Facts about a dataset that only the readers of one convention use; a reader that ignores them still reads every value                 |
| axis name       | The string that identifies an axis in a model                                                                                         |
| id              | The integer id of a component or of a supplemental attribute in its system                                                            |
| uuid            | The UUID of a system                                                                                                                  |
| execution index | The position on the execution axis, from 1                                                                                            |
| label           | One string entry of a component, aggregate, or label axis                                                                             |
| aggregate axis  | An axis with one row for each set of entities that has no id of its own; each row stores a label and the ids and types of its members |
| bundle          | The directory of one serialized system in the artifact                                                                                |

## The OpenAPI serde

The IS types (`IS.OutputsDocument`, `IS.OutputsModel`, and the axis and dataset types) are the model of the artifact, and all IS logic uses them.
`src/outputs/openapi_serde.jl` is the only file that names `InfrastructureOutputSchemas`: `to_openapi` and `from_openapi` convert between the IS types and the generated structs, and the generated `encode` and `decode` read and write the JSON.
IS derives the axis `kind`, `group`, and `path` from the other fields, so a producer never sets them.

## Example

```julia
using InfrastructureSystems, Dates, Test
const IS = InfrastructureSystems

dir = mktempdir()
source_data_uuid = "11111111-2222-3333-4444-555555555555"
bundle = "system-1"

# 1. Declare the axes of the model.
time_axis = IS.TimeAxis(Dates.DateTime(2024, 1, 1), Dates.Hour(1), 3)
pipe_axis = IS.ComponentAxis([IS.ComponentAxisColumn("ExamplePipe")], 2)

# 2. Declare one dataset. Its name identifies it in the model. It names its axes in
# storage order.
dataset = IS.dataset_descriptor(
    "ExampleFlowVariable__ExamplePipe", "ExampleFlowVariable",
    IS.OutputAxis[time_axis, pipe_axis];
    quantity_kind = "VolumeFlow", unit_system = IS.NU, natural_units = "m3/s",
)

# 3. Put the model in a document.
model = IS.OutputsModel(;
    name = "model", model_type = "emulation", source_data_uuid = source_data_uuid,
    supports_realized_values_post_calculation = false,
    settings = Dict{String, Any}(),
    axes = IS.OutputAxis[time_axis, pipe_axis], datasets = [dataset],
)
producer = IS.ProducerInfo("Example", "0.1.0", "julia $VERSION")
doc = IS.OutputsDocument("single", producer, Dict(source_data_uuid => bundle), [model])

# 4. Give the ids and labels of each component axis, by model name and axis name.
axis_data = Dict(
    ("model", IS.axis_name(pipe_axis)) => IS.AxisData([1 2], ["pipe1" "pipe2"]),
)

# 5. Write. The array is in Julia order: the reverse of the dataset axes.
writer = IS.open_outputs_writer(dir, doc; axis_data = axis_data)
values = [1.0 2.0 3.0; 4.0 5.0 6.0]
IS.write_values!(writer, "model", IS.get_name(dataset), values)
mkpath(joinpath(dir, bundle))  # The package that owns the system writes its bundle here.
IS.finalize!(writer; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)

# 6. Read.
reader = IS.open_outputs_reader(dir)
read_values, axis_names =
    IS.read_dataset(reader, "model", "ExampleFlowVariable__ExamplePipe")
@test read_values == values
@test axis_names == ["ExamplePipe", "time"]
@test IS.get_timestamps(IS.read_axis_data(reader, "model", "time")) ==
      IS.axis_timestamps(time_axis)
@test IS.get_labels(IS.read_axis_data(reader, "model", "ExamplePipe")) == ["pipe1" "pipe2"]
@test IS.get_status(IS.get_document(reader)) ==
      IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
```

`test/test_outputs_example.jl` runs this code.
A producer that has its own key types (for example InfrastructureOptimizationModels) maps each key type to these plain values.

## Datasets of the same entry type

Two datasets of one model with the same entry type, the same qualifiers, and the same axis signature must not share a row.
[`InfrastructureSystems.axis_signature`](@ref) returns the axis signature of a dataset: the kind of each axis, the column types of each component axis, and the name of each label or aggregate axis.
The signature leaves out the subset, so two component axes with the same column types have the same signature.
[`InfrastructureSystems.component_column_types`](@ref) returns the column types of each component axis of a dataset.

A component row is its tuple of ids, and an aggregate row is the set of its member ids.
Two datasets share a row when their axes share a row at every component and aggregate position.
`IS.validate_document` has no axis data.
It rejects two such datasets when they have no component or aggregate axis, or when they use the same axes at every component and aggregate position and none of those axes has length 0.
`IS.open_outputs_writer` and `IS.validate_components` compare the rows.
They also reject an axis that holds one row twice and an aggregate row that names one member twice.

`IS.dataset_descriptor` takes `qualifiers` and `annotations`.
Put each fact about a dataset in one place:

  - Put an entity in a component axis column, never in a qualifier.
    Two datasets of one entry type about different entities, such as one variable on two sets of pipes, use two axes with different subsets and do not share a row.
  - Put a constant that tells apart datasets on the same rows in `qualifiers`, such as `bound` = `lower` and `bound` = `upper`.
  - Put a fact that only the readers of one convention use in `annotations`.
    A reader that ignores the annotations still reads every value correctly.

## Aggregate axes

An `IS.AggregateAxis(name, length)` has one row for each set of entities that has no id of its own, such as a group of parallel pipes.
Its name is lower snake case.
A subset (`IS.AggregateAxis(name, length, subset)`) makes the axis name `name__subset`.
The producer gives an `IS.AggregateAxisData` for it: one label per row, and the ids and the type names of the members of each row.
Every row has at least one member, and the members of one row may have different types.
Every label is non-empty and no two rows of one axis have the same label, because readers use the labels as column names.
`IS.validate_components` resolves each member id in the system and compares the type name of the entity with the stored member type.

```julia
data = IS.AggregateAxisData(
    ["j1_j2_twin", "p7"], [[11, 12], [13]], [["Pipe", "Compressor"], ["Pipe"]],
)
```

A producer can store data that IS does not interpret in an attachment.
Declare it with `IS.OutputAttachment(; name, format, format_version)` in `attachments` of the `OutputsModel`.
Write it with `IS.write_attachment!(f, writer, model_name, name)` before `finalize!`.
Read it with `IS.open_attachment(f, reader, model_name, name)`.
In both calls, `f` receives the HDF5 group of the attachment.
`IS.write_outputs` throws for a document that declares an attachment. Use the writer instead.

A domain package can reject a document with a `check` function.
`open_outputs_writer`, `open_outputs_reader`, and `write_outputs` accept it as a keyword.
IS calls `check(json)` with the JSON form of the document (`Dict{String, Any}`) after `validate_document`.
The default does nothing.
