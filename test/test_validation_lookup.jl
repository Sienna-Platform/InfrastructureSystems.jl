# The validation of components with the descriptors of their container.

_messages(logs) = [(l.level, l.message) for l in logs]

function _check_twice(components, component)
    return map(1:2) do _
        logs, result = Test.collect_test_logs(; min_level = Logging.Warn) do
            try
                IS.check_component(components, component)
                return "valid"
            catch e
                return sprint(showerror, e)
            end
        end
        return _messages(logs), result
    end
end

function _descriptor_components(struct_name, field_names)
    fields = [Dict{String, Any}("name" => n) for n in field_names]
    for field in fields
        field["name"] == "val" &&
            (field["valid_range"] = Dict("min" => 0, "max" => 10))
    end
    descriptors = [Dict{String, Any}("struct_name" => struct_name, "fields" => fields)]
    return IS.Components(IS.TimeSeriesManager(; in_memory = true), descriptors)
end

@testset "Validation results and warnings repeat for each check of a type" begin
    all_fields = ["name", "val", "val2", "internal"]
    components = _descriptor_components("TestComponent", all_fields)
    valid = _check_twice(components, IS.TestComponent("a", 1))
    @test valid == fill((Tuple{Any, Any}[], "valid"), 2)

    invalid = _check_twice(components, IS.TestComponent("b", 11))
    @test invalid[1] == invalid[2]
    @test invalid[1][1] == [(Logging.Error, "Invalid range")]
    @test occursin("has an invalid field", invalid[1][2])

    no_type = _check_twice(components, IS.SimpleTestComponent("c", 1))
    warning = "struct SimpleTestComponent does not exist in validation configuration file, validation skipped"
    @test no_type == fill(([(Logging.Warn, warning)], "valid"), 2)

    partial = _descriptor_components("TestComponent", ["name", "val"])
    no_field = _check_twice(partial, IS.TestComponent("d", 1))
    warnings = [
        (Logging.Warn, "field $f does not exist in TestComponent validation config")
        for
        f in ("val2", "internal")
    ]
    @test no_field == fill((warnings, "valid"), 2)
end

@testset "Two containers have their own descriptors" begin
    component = IS.TestComponent("a", 5)
    wide = _descriptor_components("TestComponent", ["name", "val", "val2", "internal"])
    narrow = _descriptor_components("TestComponent", ["name", "val", "val2", "internal"])
    narrow.validation_descriptors[1]["fields"][2]["valid_range"] =
        Dict("min" => 0, "max" => 1)
    @test only(unique(last.(_check_twice(wide, component)))) == "valid"
    @test all(occursin("invalid field", r) for r in last.(_check_twice(narrow, component)))
end
