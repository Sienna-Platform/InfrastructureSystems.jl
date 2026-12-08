# The SupplementalAttributeManager-level API is normally driven by SystemData, which assigns
# integer ids. These manager-direct tests have no system, so assign ids manually to mimic
# attachment. Returns the object so it can be used inline.
_id!(obj, id) = (IS.set_id!(obj, id); obj)

# Associations live in the time series store, which a bare manager has no system to get
# one from. Give each manager-direct test its own in-memory store.
_attr_mgr() = IS.SupplementalAttributeManager(IS.Store(; in_memory = true))

function _geo(x, id)
    geo_json = Dict("type" => "Point", "coordinates" => [x, 0.0])
    return _id!(IS.GeographicInfo(; geo_json = geo_json), id)
end

# The TestSupplemental/GeographicInfo pair with consecutive ids that the bulk-update tests
# attach.
function _make_attr_pair(value, x, first_id)
    return _id!(IS.TestSupplemental(; value = value), first_id), _geo(x, first_id + 1)
end

@testset "Test add_supplemental_attribute" begin
    mgr = _attr_mgr()
    geo_supplemental_attribute = _id!(IS.GeographicInfo(), 2)
    component = _id!(IS.TestComponent("component1", 5), 1)
    IS.add_supplemental_attribute!(mgr, component, geo_supplemental_attribute)
    @test length(mgr.data) == 1
    @test length(mgr.data[IS.GeographicInfo]) == 1
    @test IS.get_num_attributes(mgr.associations) == 1
    @test_throws ArgumentError IS.add_supplemental_attribute!(
        mgr,
        component,
        geo_supplemental_attribute,
    )
end

@testset "Test get_supplemental_attributes filter_func variant with no manager" begin
    # A component never attached to a SystemData has no shared_system_references, so
    # `_get_supplemental_attributes_manager` returns `nothing`. Regression test: this used to
    # return `[supplemental_attribute_type]` -- a one-element `Vector{DataType}` holding the
    # type itself -- instead of an empty `Vector{T}`.
    component = IS.TestComponent("component1", 1)
    @test isnothing(IS._get_supplemental_attributes_manager(component))
    result = IS.get_supplemental_attributes(_ -> true, IS.GeographicInfo, component)
    @test result == IS.GeographicInfo[]
    @test typeof(result) === Vector{IS.GeographicInfo}
end

@testset "Test bulk addition of supplemental attributes" begin
    mgr = _attr_mgr()
    attr1 = _geo(1.0, 2)
    attr2 = _geo(2.0, 3)
    component = _id!(IS.TestComponent("component1", 1), 1)
    IS.begin_supplemental_attributes_update(mgr) do
        IS.add_supplemental_attribute!(mgr, component, attr1)
        IS.add_supplemental_attribute!(mgr, component, attr2)
    end
    @test length(mgr.data) == 1
    @test length(mgr.data[IS.GeographicInfo]) == 2
    @test IS.get_num_attributes(mgr.associations) == 2
end

@testset "Test bulk addition of supplemental attributes with error" begin
    mgr = _attr_mgr()
    attr1, attr2 = _make_attr_pair(1.0, 2.0, 2)
    component = _id!(IS.TestComponent("component1", 1), 1)
    @test_throws(
        ArgumentError,
        IS.begin_supplemental_attributes_update(mgr) do
            IS.add_supplemental_attribute!(mgr, component, attr1)
            IS.add_supplemental_attribute!(mgr, component, attr2)
            IS.add_supplemental_attribute!(mgr, component, attr2)
        end,
    )
    @test length(mgr.data) == 0
    @test IS.get_num_attributes(mgr.associations) == 0
end

@testset "Test bulk addition of supplemental attributes with error, existing attrs" begin
    mgr = _attr_mgr()
    attr1, attr2 = _make_attr_pair(1.0, 2.0, 2)
    component = _id!(IS.TestComponent("component1", 1), 1)
    IS.begin_supplemental_attributes_update(mgr) do
        IS.add_supplemental_attribute!(mgr, component, attr1)
        IS.add_supplemental_attribute!(mgr, component, attr2)
    end

    attr3, attr4 = _make_attr_pair(3.0, 3.0, 4)
    @test_throws(
        ArgumentError,
        IS.begin_supplemental_attributes_update(mgr) do
            IS.add_supplemental_attribute!(mgr, component, attr3)
            IS.add_supplemental_attribute!(mgr, component, attr4)
            IS.add_supplemental_attribute!(mgr, component, attr4)
        end,
    )
    @test length(mgr.data) == 2
    @test length(mgr.data[IS.TestSupplemental]) == 1
    @test length(mgr.data[IS.GeographicInfo]) == 1
    @test IS.get_num_attributes(mgr.associations) == 2
end

@testset "Test a failed update on a read-only store keeps its own error" begin
    path = joinpath(mktempdir(), "store.h5")
    writable = IS.Store(; in_memory = true)
    IS.serialize(writable, path)
    IS.close!(writable)
    store = IS.open_infrastore_store(path; read_only = true)
    mgr = IS.SupplementalAttributeManager(store)
    @test_throws(
        "the update failed",
        IS.begin_supplemental_attributes_update(mgr) do
            throw(ArgumentError("the update failed"))
        end,
    )
    IS.close!(store)
end

@testset "Test bulk removal of supplemental attributes with error" begin
    mgr = _attr_mgr()
    attr1 = _id!(IS.TestSupplemental(; value = 1.0), 2)
    attr2 = _id!(IS.TestSupplemental(; value = 2.0), 3)
    attr3 = _id!(
        IS.GeographicInfo(;
            geo_json = Dict("type" => "Point", "coordinates" => [3.0, 0.0]),
        ),
        4,
    )
    component = _id!(IS.TestComponent("component1", 1), 1)
    IS.begin_supplemental_attributes_update(mgr) do
        IS.add_supplemental_attribute!(mgr, component, attr1)
        IS.add_supplemental_attribute!(mgr, component, attr2)
        IS.add_supplemental_attribute!(mgr, component, attr3)
    end

    @test_throws(
        ArgumentError,
        IS.begin_supplemental_attributes_update(mgr) do
            IS.remove_supplemental_attribute!(mgr, component, attr2)
            IS.remove_supplemental_attribute!(mgr, component, attr3)
            IS.remove_supplemental_attribute!(mgr, component, attr3)
        end,
    )
    @test length(mgr.data) == 2
    @test length(mgr.data[IS.TestSupplemental]) == 2
    @test length(mgr.data[IS.GeographicInfo]) == 1
    @test IS.get_num_attributes(mgr.associations) == 3
end

@testset "Test clear_supplemental_attributes" begin
    data = IS.SystemData(; time_series_in_memory = true)
    geo_supplemental_attribute = IS.GeographicInfo()
    component1 = IS.TestComponent("component1", 5)
    component2 = IS.TestComponent("component2", 6)
    IS.add_component!(data, component1)
    IS.add_component!(data, component2)
    IS.add_supplemental_attribute!(data, component1, geo_supplemental_attribute)
    IS.add_supplemental_attribute!(data, component2, geo_supplemental_attribute)
    @test IS.get_num_supplemental_attributes(data) == 1

    IS.clear_supplemental_attributes!(component1)
    @test IS.get_num_supplemental_attributes(data) == 1
    IS.clear_supplemental_attributes!(data)
    supplemental_attributes = IS.get_supplemental_attributes(IS.GeographicInfo, data)
    @test IS.get_num_supplemental_attributes(data) == 0
end

@testset "Test remove supplemental_attribute association on remove_component" begin
    data = IS.SystemData(; time_series_in_memory = true)
    mgr = data.supplemental_attribute_manager
    attribute = IS.GeographicInfo()
    component1 = IS.TestComponent("component1", 5)
    component2 = IS.TestComponent("component2", 6)
    IS.add_component!(data, component1)
    IS.add_component!(data, component2)
    IS.add_supplemental_attribute!(data, component1, attribute)
    IS.add_supplemental_attribute!(data, component2, attribute)
    components = IS.get_components(IS.TestComponent, data)
    @test length(components) == 2
    @test IS.get_num_supplemental_attributes(data) == 1

    IS.remove_component!(data, component1)
    components = IS.get_components(IS.TestComponent, data)
    @test length(components) == 1
    @test IS.get_num_supplemental_attributes(data) == 1
    @test length(
        IS.list_associated_component_ids(mgr.associations, attribute, nothing),
    ) == 1
end

@testset "Test remove_supplemental_attribute" begin
    mgr = _attr_mgr()
    geo_supplemental_attribute = _id!(IS.GeographicInfo(), 2)
    component = _id!(IS.TestComponent("component1", 5), 1)
    IS.add_supplemental_attribute!(mgr, component, geo_supplemental_attribute)
    @test IS.get_num_attributes(mgr.associations) == 1
    @test_throws ArgumentError IS.remove_supplemental_attribute!(
        mgr,
        geo_supplemental_attribute,
    )
    IS.remove_supplemental_attribute!(mgr, component, geo_supplemental_attribute)
    @test_throws ArgumentError IS.remove_supplemental_attribute!(
        mgr,
        component,
        geo_supplemental_attribute,
    )
    @test IS.get_num_attributes(mgr.associations) == 0
    @test_throws ArgumentError IS.get_supplemental_attribute(
        mgr,
        IS.get_id(geo_supplemental_attribute),
    )
end

@testset "Test supplemental attribute attached to multiple components" begin
    data = IS.SystemData()
    geo_supplemental_attribute = IS.GeographicInfo()
    component1 = IS.TestComponent("component1", 5)
    component2 = IS.TestComponent("component2", 7)
    IS.add_component!(data, component1)
    IS.add_component!(data, component2)
    IS.add_supplemental_attribute!(data, component1, geo_supplemental_attribute)
    IS.add_supplemental_attribute!(data, component2, geo_supplemental_attribute)
    @test IS.get_num_supplemental_attributes(data) == 1

    IS.remove_supplemental_attribute!(data, component1, geo_supplemental_attribute)
    @test IS.get_num_supplemental_attributes(data) == 1
    IS.remove_supplemental_attribute!(data, component2, geo_supplemental_attribute)
    @test IS.get_num_supplemental_attributes(data) == 0
end

@testset "Test iterate_SupplementalAttributeManager" begin
    mgr = _attr_mgr()
    geo_supplemental_attribute = _id!(IS.GeographicInfo(), 2)
    component = _id!(IS.TestComponent("component1", 5), 1)
    IS.add_supplemental_attribute!(mgr, component, geo_supplemental_attribute)
    @test length(collect(IS.iterate_supplemental_attributes(mgr))) == 1
end

@testset "Summarize SupplementalAttributeManager" begin
    mgr = _attr_mgr()
    geo_supplemental_attribute = _id!(IS.GeographicInfo(), 2)
    component = _id!(IS.TestComponent("component1", 5), 1)
    IS.add_supplemental_attribute!(mgr, component, geo_supplemental_attribute)
    summary(devnull, mgr)
end

@testset "Test supplemental_attributes serialization" begin
    data = IS.SystemData()
    geo_supplemental_attribute = IS.GeographicInfo()
    component = IS.TestComponent("component1", 5)
    IS.add_component!(data, component)
    IS.add_supplemental_attribute!(data, component, geo_supplemental_attribute)
    mgr = data.supplemental_attribute_manager
    serialized = IS.serialize(mgr)
    @test keytype(serialized) === String
    @test length(serialized["attributes"]) == 1
    # Associations are persisted by the time series store's `.sqlite` sidecar, not by
    # this dict, so the serialized form deliberately carries no "associations" key.
    @test !haskey(serialized, "associations")
    @test IS.get_num_attributes(mgr.associations) == 1
end

@testset "Add time series to supplemental_attribute" begin
    data = IS.SystemData()
    initial_time = Dates.DateTime("2020-09-01")
    resolution = Dates.Hour(1)
    ta = TimeSeries.TimeArray(range(initial_time; length = 24, step = resolution), ones(24))
    ts = IS.SingleTimeSeries(; data = ta, name = "test")
    components = IS.TestComponent[]
    attrs = IS.TestSupplemental[]

    for i in 1:3
        name = "component_$(i)"
        component = IS.TestComponent(name, 5)
        IS.add_component!(data, component)
        supp_attribute = IS.TestSupplemental(; value = Float64(i))
        IS.add_supplemental_attribute!(data, component, supp_attribute)
        IS.add_time_series!(data, supp_attribute, ts)
        push!(components, component)
        push!(attrs, supp_attribute)
    end

    for attribute in IS.iterate_supplemental_attributes(data)
        ts_ = IS.get_time_series(IS.SingleTimeSeries, attribute, "test")
        @test IS.get_initial_timestamp(ts_) == initial_time
    end

    @test length(collect(IS.iterate_supplemental_attributes_with_time_series(data))) == 3
    @test IS.get_num_time_series(data) == 1
    IS.remove_supplemental_attribute!(data, components[1], attrs[1])
    @test IS.get_num_time_series(data) == 1
    IS.remove_supplemental_attribute!(data, components[2], attrs[2])
    @test IS.get_num_time_series(data) == 1
    IS.remove_supplemental_attribute!(data, components[3], attrs[3])
    @test IS.get_num_time_series(data) == 0
end

@testset "Test assign_new_id! for component with supplemental attributes" begin
    data = IS.SystemData()
    geo = IS.GeographicInfo()
    other = IS.TestSupplemental(; value = 1.1)
    component1 = IS.TestComponent("component1", 5)
    IS.add_component!(data, component1)
    IS.add_supplemental_attribute!(data, component1, geo)
    IS.add_supplemental_attribute!(data, component1, other)
    IS.assign_new_id!(data, component1)
    @test typeof(IS.get_supplemental_attribute(component1, IS.get_id(geo))) ===
          IS.GeographicInfo
    @test typeof(IS.get_supplemental_attribute(component1, IS.get_id(other))) ===
          IS.TestSupplemental
    geo_attrs = collect(IS.get_supplemental_attributes(IS.GeographicInfo, component1))
    @test length(geo_attrs) == 1
    @test geo_attrs[1] == geo
    ts_attrs = collect(IS.get_supplemental_attributes(IS.TestSupplemental, component1))
    @test length(ts_attrs) == 1
    @test ts_attrs[1] == other
end

@testset "Test counts of supplemental attribute" begin
    data = IS.SystemData()
    geo_supplemental_attribute = IS.GeographicInfo()
    component1 = IS.TestComponent("component1", 5)
    component2 = IS.TestComponent("component2", 7)
    IS.add_component!(data, component1)
    IS.add_component!(data, component2)
    IS.add_supplemental_attribute!(data, component1, geo_supplemental_attribute)
    IS.add_supplemental_attribute!(data, component2, geo_supplemental_attribute)
    IS.add_supplemental_attribute!(
        data,
        component1,
        IS.TestSupplemental(; value = Float64(1)),
    )
    IS.add_supplemental_attribute!(
        data,
        component2,
        IS.TestSupplemental(; value = Float64(2)),
    )
    df = IS.get_supplemental_attribute_summary_table(data)
    for (a_type, c_type) in
        zip(("GeographicInfo", "TestSupplemental"), ("TestComponent", "TestComponent"))
        subdf = filter(x -> x.attribute_type == a_type && x.component_type == c_type, df)
        @test DataFrames.nrow(subdf) == 1
        @test subdf[!, "count"][1] == 2
    end

    counts = IS.get_supplemental_attribute_counts_by_type(data)
    types = Set{String}()
    @test length(counts) == 2
    for item in counts
        @test item["count"] == 2
        push!(types, item["type"])
    end
    @test sort!(collect(types)) == ["GeographicInfo", "TestSupplemental"]

    @test IS.get_num_components_with_supplemental_attributes(data) == 2

    # The attributes can be counted in the assocation table or in the attribute dicts.
    @test IS.get_num_supplemental_attributes(data) == 3
    @test IS.get_num_members(data.supplemental_attribute_manager) == 3

    # 4 association rows over 3 distinct attributes: one attribute is shared by both
    # components.
    @test IS.get_num_associations(data.supplemental_attribute_manager.associations) == 4
end

@testset "Test many-to-many associations" begin
    mgr = _attr_mgr()
    component1 = _id!(IS.TestComponent("component1", 5), 1)
    component2 = _id!(IS.TestComponent("component2", 7), 2)

    # Add several associations to create data for optimization
    for i in 1:10
        attr = _id!(IS.TestSupplemental(; value = Float64(i)), i)
        IS.add_supplemental_attribute!(mgr, component1, attr)
        IS.add_supplemental_attribute!(mgr, component2, attr)
    end

    # Every attribute is attached to both components: 10 distinct attributes, 20 rows.
    @test IS.get_num_attributes(mgr.associations) == 10
    @test IS.get_num_associations(mgr.associations) == 20
    @test IS.get_num_components_with_attributes(mgr.associations) == 2
    @test IS.has_association(mgr.associations, component1)
    @test IS.has_association(mgr.associations, component2)
    @test length(
        IS.list_associated_supplemental_attribute_ids(mgr.associations, component1),
    ) == 10
end

@testset "get_attr_value(::TestSupplemental)" begin
    attr = IS.TestSupplemental(; value = 42.0)
    @test IS.get_attr_value(attr) == 42.0
end

@testset "supplemental attribute transaction rolls back in-place mutations" begin
    # IDs are assigned at the `SystemData` level, so populate the manager through a
    # `SystemData` rather than constructing a bare manager (whose `add` requires an
    # already-assigned ID).
    data = IS.SystemData()
    mgr = data.supplemental_attribute_manager
    attr = IS.GeographicInfo(;
        geo_json = Dict{String, Any}("type" => "Point", "coordinates" => [1.0, 0.0]),
    )
    component = IS.TestComponent("component1", 1)
    IS.add_component!(data, component)
    IS.add_supplemental_attribute!(data, component, attr)

    @test_throws ErrorException IS.begin_supplemental_attributes_update(mgr) do
        stored = IS.get_supplemental_attribute(mgr, IS.get_id(attr))
        IS.get_geo_json(stored)["coordinates"] = [999.0, 0.0]
        error("boom")
    end

    stored = IS.get_supplemental_attribute(mgr, IS.get_id(attr))
    @test IS.get_geo_json(stored)["coordinates"] == [1.0, 0.0]
end

@testset "supplemental attribute rollback does not clone the manager" begin
    data = IS.SystemData()
    mgr = data.supplemental_attribute_manager
    attr = IS.GeographicInfo(;
        geo_json = Dict{String, Any}("type" => "Point", "coordinates" => [1.0, 0.0]),
    )
    component = IS.TestComponent("component1", 1)
    IS.add_component!(data, component)
    IS.add_supplemental_attribute!(data, component, attr)

    stored_before = IS.get_supplemental_attribute(mgr, IS.get_id(attr))
    original_refs = IS.get_shared_system_references(stored_before)

    @test_throws ErrorException IS.begin_supplemental_attributes_update(mgr) do
        error("boom")
    end

    stored = IS.get_supplemental_attribute(mgr, IS.get_id(attr))
    refs = IS.get_shared_system_references(stored)
    @test refs === original_refs
    @test refs.supplemental_attribute_manager === mgr
    @test refs.time_series_manager === data.time_series_manager
end

@testset "DataSource construction and plain accessors" begin
    ds = IS.DataSource(;
        organization = "U.S. EIA",
        retrieved_at = Dates.DateTime("2026-06-20T14:03:00"),
        fields = ["operation_cost", "rating"],
    )
    @test IS.get_organization(ds) == "U.S. EIA"
    @test IS.get_retrieved_at(ds) == Dates.DateTime("2026-06-20T14:03:00")
    @test IS.get_fields(ds) == ["operation_cost", "rating"]
    @test IS.get_dataset(ds) == ""
    @test IS.get_url(ds) == ""
    @test IS.get_version(ds) == ""
    @test IS.get_confidence(ds) == ""
    @test IS.get_extra(ds) == Dict{String, Any}()
    @test IS.get_id(ds) == IS.get_id(IS.get_internal(ds))

    IS.set_organization!(ds, "NREL")
    IS.set_dataset!(ds, "EIA-860 2023, Schedule 3")
    IS.set_url!(ds, "https://www.eia.gov/electricity/data/eia860/")
    IS.set_version!(ds, "2023 final")
    IS.set_confidence!(ds, "high")
    IS.set_retrieved_at!(ds, Dates.DateTime("2026-06-21T00:00:00"))
    IS.set_fields!(ds, ["rating"])
    IS.set_extra!(ds, Dict{String, Any}("license" => "Public Domain"))
    @test IS.get_organization(ds) == "NREL"
    @test IS.get_dataset(ds) == "EIA-860 2023, Schedule 3"
    @test IS.get_url(ds) == "https://www.eia.gov/electricity/data/eia860/"
    @test IS.get_version(ds) == "2023 final"
    @test IS.get_confidence(ds) == "high"
    @test IS.get_retrieved_at(ds) == Dates.DateTime("2026-06-21T00:00:00")
    @test IS.get_fields(ds) == ["rating"]
    @test IS.get_extra(ds)["license"] == "Public Domain"
end

@testset "DataSource optional fields and add_field!" begin
    ds = IS.DataSource(;
        organization = "U.S. EIA",
        retrieved_at = Dates.DateTime("2026-06-20T14:03:00"),
        fields = String[],
    )
    @test IS.has_published_at(ds) == false
    @test_throws ArgumentError IS.get_published_at(ds)
    @test IS.has_recorded_by(ds) == false
    @test_throws ArgumentError IS.get_recorded_by(ds)

    IS.set_published_at!(ds, Dates.DateTime("2024-09-01T00:00:00"))
    IS.set_recorded_by!(ds, "sienna-ingest@2.3.1")
    @test IS.has_published_at(ds) == true
    @test IS.get_published_at(ds) == Dates.DateTime("2024-09-01T00:00:00")
    @test IS.has_recorded_by(ds) == true
    @test IS.get_recorded_by(ds) == "sienna-ingest@2.3.1"

    IS.add_field!(ds, "operation_cost")
    IS.add_field!(ds, "rating")
    @test IS.get_fields(ds) == ["operation_cost", "rating"]
end

@testset "DataSource shared across components" begin
    data = IS.SystemData()
    ds = IS.DataSource(;
        organization = "U.S. EIA",
        retrieved_at = Dates.DateTime("2026-06-20T14:03:00"),
        fields = String[],
    )
    component1 = IS.TestComponent("component1", 5)
    component2 = IS.TestComponent("component2", 7)
    IS.add_component!(data, component1)
    IS.add_component!(data, component2)
    IS.add_supplemental_attribute!(data, component1, ds)
    IS.add_supplemental_attribute!(data, component2, ds)
    @test IS.get_num_supplemental_attributes(data) == 1
    @test length(collect(IS.get_supplemental_attributes(IS.DataSource, data))) == 1

    IS.remove_supplemental_attribute!(data, component1, ds)
    @test IS.get_num_supplemental_attributes(data) == 1
    IS.remove_supplemental_attribute!(data, component2, ds)
    @test IS.get_num_supplemental_attributes(data) == 0
end

@testset "DataSource OpenAPI timestamps are UTC" begin
    ds = IS.DataSource(;
        organization = "U.S. EIA",
        retrieved_at = Dates.DateTime("2026-06-20T14:03:00"),
        fields = ["rating"],
        published_at = Dates.DateTime("2024-09-01T00:00:00"),
    )
    po = IS.to_openapi(ds, 1)
    @test po.retrieved_at ==
          IS.TimeZones.ZonedDateTime(2026, 6, 20, 14, 3, IS.TimeZones.TimeZone("UTC"))
    @test po.published_at ==
          IS.TimeZones.ZonedDateTime(2024, 9, 1, IS.TimeZones.TimeZone("UTC"))
    back = IS.from_openapi(po)
    @test IS.get_retrieved_at(back) == IS.get_retrieved_at(ds)
    @test IS.get_published_at(back) == IS.get_published_at(ds)

    shifted = InfrastructureCoreOpenAPIModels.DataSource(;
        id = 1,
        fields = ["rating"],
        retrieved_at = IS.TimeZones.ZonedDateTime(
            2026, 6, 20, 16, 3, IS.TimeZones.TimeZone("Europe/Berlin"),
        ),
    )
    @test IS.get_retrieved_at(IS.from_openapi(shifted)) ==
          Dates.DateTime("2026-06-20T14:03:00")
    @test !IS.has_published_at(IS.from_openapi(shifted))
end

@testset "DataSource serialization round-trip" begin
    ds = IS.DataSource(;
        organization = "U.S. EIA",
        retrieved_at = Dates.DateTime("2026-06-20T14:03:00"),
        fields = ["operation_cost"],
        dataset = "EIA-860 2023, Schedule 3",
        url = "https://www.eia.gov/electricity/data/eia860/",
        version = "2023 final",
        published_at = Dates.DateTime("2024-09-01T00:00:00"),
        confidence = "high",
        recorded_by = "sienna-ingest@2.3.1",
        extra = Dict{String, Any}("license" => "Public Domain"),
    )
    back = IS.from_json(IS.to_json(ds), IS.DataSource)
    @test IS.get_organization(back) == IS.get_organization(ds)
    @test IS.get_retrieved_at(back) == IS.get_retrieved_at(ds)
    @test IS.get_dataset(back) == IS.get_dataset(ds)
    @test IS.get_url(back) == IS.get_url(ds)
    @test IS.get_version(back) == IS.get_version(ds)
    @test IS.get_published_at(back) == IS.get_published_at(ds)
    @test IS.get_confidence(back) == IS.get_confidence(ds)
    @test IS.get_recorded_by(back) == IS.get_recorded_by(ds)
    @test IS.get_fields(back) == IS.get_fields(ds)
    @test IS.get_extra(back)["license"] == "Public Domain"
    @test IS.get_id(back) == IS.get_id(ds)

    ds2 = IS.DataSource(;
        organization = "NREL",
        retrieved_at = Dates.DateTime("2026-04-15T00:00:00"),
        fields = String[],
    )
    back2 = IS.from_json(IS.to_json(ds2), IS.DataSource)
    @test IS.has_published_at(back2) == false
    @test IS.has_recorded_by(back2) == false
    @test IS.get_fields(back2) == String[]
end
