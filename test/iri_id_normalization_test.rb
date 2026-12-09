require 'test_helper'

# Regression test for doubled entity IRIs such as
#   https://data.archiefpunt.be/onderwerpen/https://data.archiefpunt.be/onderwerpen/1002-...
#
# Entity URIs are built as "<graph_name><class>/<id>". Model#initialize already
# normalises a full-IRI id (make_id_for, since 0.86.0), but an id assigned after
# construction (entity.id = "https://...") bypassed that and was concatenated as-is.
# Every URI builder now goes through Solis::Model.normalize_id.
class IriIdNormalizationTest < Minitest::Test
  def setup
    Solis::ConfigFile.path = './test/resources'
    options = Solis::ConfigFile[:solis].merge(embedded_readonly: [])
    @solis = Solis::Graph.new(Solis::Shape::Reader::File.read(Solis::ConfigFile[:solis][:shacl]), options)
    @graph_name = Teacher.graph_name # http://solis.template/
  end

  def test_normalize_id
    assert_equal 'abc', Solis::Model.normalize_id('abc')
    assert_equal 'abc', Solis::Model.normalize_id("#{@graph_name}teachers/abc")
    assert_equal 'abc', Solis::Model.normalize_id(RDF::URI("#{@graph_name}teachers/abc"))
    assert_nil Solis::Model.normalize_id(nil)
  end

  def test_full_iri_id_in_constructor_is_normalised
    teacher = Teacher.new({ id: "#{@graph_name}teachers/t-iri-1" })
    assert_equal 't-iri-1', teacher.id
    assert_equal "#{@graph_name}teachers/t-iri-1", teacher.graph_id
  end

  def test_full_iri_id_assigned_after_construction_does_not_double_prefix
    teacher = Teacher.new({ id: 't-placeholder' })
    teacher.id = "#{@graph_name}teachers/t-iri-2"

    schedule = Schedule.new({
      id: 'sch-iri-1',
      teacher: teacher,
      course: { id: 'c-iri-1' },
      start_date: Time.now,
      end_date: Time.now
    })
    graph = schedule.send(:as_graph, schedule, deep: false)

    objects = graph.statements.map { |st| st.object.to_s }
    subjects = graph.statements.map { |st| st.subject.to_s }

    assert_includes objects, "#{@graph_name}teachers/t-iri-2"
    refute (objects + subjects).any? { |v| v =~ %r{/https?://} }, 'doubled IRI prefix found in serialized graph'
    assert_equal "#{@graph_name}teachers/t-iri-2", teacher.graph_id
  end
end
