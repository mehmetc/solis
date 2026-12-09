require_relative 'shape/reader/file'
require_relative 'shape/reader/sheet'
require_relative 'shape/data_types'

module Solis
  module Shape
    def self.from_graph(graph)
      class << self
        def parse_graph(graph)
          shapes = {}
          #puts query.execute(graph).to_csv

          query.execute(graph) do |solution|
            parse_solution(shapes, solution)
          end

          add_labels(shapes, graph)

          # shapes = add_missing_attributes(shapes)
          shapes
        rescue Solis::Error::GeneralError => e
          raise "Unable to parse shapes: #{e.message}"
        end

        def lookup_datatype(datatype, node)
          if datatype =~ /^http:\/\/www.w3.org\/2001\/XMLSchema#/
            case datatype
            when /^http:\/\/www.w3.org\/2001\/XMLSchema#anyURI/
              :anyuri
            when /http:\/\/www.w3.org\/2001\/XMLSchema#duration/
              :duration
            when /http:\/\/www.w3.org\/2001\/XMLSchema#integer/
              :integer
            when /http:\/\/www.w3.org\/2001\/XMLSchema#int/
              :integer
            when /http:\/\/www.w3.org\/2001\/XMLSchema#dateTime/
              :datetime
            when /http:\/\/www.w3.org\/2001\/XMLSchema#date/
              :date
            when /http:\/\/www.w3.org\/2001\/XMLSchema#time/
              :time
            when /http:\/\/www.w3.org\/2001\/XMLSchema#gYear/
              :year
            when /http:\/\/www.w3.org\/2001\/XMLSchema#string/
              :string
            when /http:\/\/www.w3.org\/2001\/XMLSchema#boolean/
              :boolean
            when /http:\/\/www.w3.org\/2001\/XMLSchema#float/
              :float
            when /http:\/\/www.w3.org\/2001\/XMLSchema#double/
              :double
            else
              #puts datatype.split('#').last.to_sym
              :string
            end
          elsif datatype =~ /http:\/\/schema.org\//
            case datatype
            when /http:\/\/schema.org\/temporalCoverage/
              :temporal_coverage
            else
              #puts datatype.split('#').last.to_sym
              :string
            end
          elsif datatype =~ /http:\/\/www.w3.org\/2006\/time/
            case datatype
            when /http:\/\/www.w3.org\/2006\/time#DateTimeInterval/
              :datetime_interval
            else
              #puts datatype.split('#').last.to_sym
              :string
            end
          elsif datatype.nil? && node.is_a?(RDF::URI)
            node.value.split('/').last.gsub(/Shape$/, '').to_sym
            # normalize ex."https://data.q.odis.be/person#Name" to Name
            #node.value.split('/').last.gsub(/Shape$/, '').split('#').last.to_sym
            #node.value.split('/').last.gsub(/Shape$/, '').gsub('#','').camelize.to_sym
          elsif datatype =~ /datatypes\/edtf/ || datatype =~ /edtf$/i
            # Library of Congress EDTF datatype
            :edtf
          elsif datatype =~ /^http:\/\/www.w3.org\/1999\/02\/22-rdf-syntax-ns/
            case datatype
            when /http:\/\/www.w3.org\/1999\/02\/22-rdf-syntax-ns#langString/
              :lang_string
            when /http:\/\/www.w3.org\/1999\/02\/22-rdf-syntax-ns#JSON/
              :json
            else
              :string
            end
          else
            :string
          end
        end

        def parse_solution(shapes, solution)
          shape_rdf = solution.targetClass
          shape_node = solution.targetNode if solution.bound?(:targetNode)
          shape_name = solution.className.value
          attribute_name = solution.attributeName.value if solution.bound?(:attributeName)
          comment = solution.comment.value if solution.bound?(:comment)
          attribute_rdf = solution.attributePath.value if solution.bound?(:attributePath)
          attribute_datatype_rdf = solution.attributeDatatype.value if solution.bound?(:attributeDatatype)
          attribute_min_count = solution.bound?(:attributeMinCount) ? solution.attributeMinCount.value.to_i : 0
          attribute_max_count = solution.bound?(:attributeMaxCount) ? solution.attributeMaxCount.value.to_i : nil
          attribute_node_kind = solution.attributeNodeKind if solution.bound?(:attributeNodeKind)
          attribute_node = solution.attributeNode if solution.bound?(:attributeNode)
          attribute_class = solution.attributeClass if solution.bound?(:attributeClass)
          attribute_comment = solution.attributeComment if solution.bound?(:attributeComment)
          attribute_order = solution.attributeOrder if solution.bound?(:attributeOrder)
          attribute_group = solution.attributeGroup if solution.bound?(:attributeGroup)

          attribute_max_count =  1 if solution.bound?(:attributeUniqueLang) && solution.attributeUniqueLang.value.eql?('true')

          # if solution.bound?(:attributeOr)
          #   pp solution
          # end

          attribute_node = attribute_class if attribute_name && attribute_datatype_rdf.nil? && attribute_node.nil?

          shape = shapes.key?(shape_name) ? shapes[shape_name] : { target_class: nil, target_node: nil, attributes: {} }
          shape[:target_class] = shape_rdf
          shape[:target_node] = shape_node
          shape[:comment] = comment

          shape[:attributes][attribute_name] = {
            path: attribute_rdf,
            datatype_rdf: attribute_datatype_rdf,
            datatype: lookup_datatype(attribute_datatype_rdf, attribute_node),
            mincount: attribute_min_count,
            maxcount: attribute_max_count,
            order: attribute_order,
            group: attribute_group,
            node: attribute_node,
            node_kind: attribute_node_kind,
            class: attribute_class,
            comment: attribute_comment
          }

          shape[:attributes].delete_if { |k, _| k.nil? }
          shapes[shape_name] = shape
        end

        # Reads the rdfs:label statements of every node shape and property shape into
        # { nl: 'Publiceren', en: 'Publish' }. This is a second pass on purpose: adding
        # rdfs:label to the main query would multiply every solution by the number of
        # languages.
        def add_labels(shapes, graph)
          graph.query([nil, RDF.type, RDF::Vocab::SHACL.NodeShape]) do |node_shape|
            shape_name = name_of(graph, node_shape.subject)
            shape = shapes[shape_name]
            next if shape.nil?

            shape[:label] = labels_of(graph, node_shape.subject)

            graph.query([node_shape.subject, RDF::Vocab::SHACL.property, nil]) do |property|
              attribute = shape[:attributes][name_of(graph, property.object)]
              next if attribute.nil?

              attribute[:label] = labels_of(graph, property.object)
              attribute[:group] = group_of(graph, attribute[:group]) unless attribute[:group].nil?
            end
          end

          shapes
        end

        # Turns a sh:PropertyGroup URI into
        #   { uri: RDF::URI, name: 'OpleidingEnLoopbaan', label: { nl: 'opleiding_en_loopbaan', en: 'education_and_career' } }
        def group_of(graph, group)
          return group if group.is_a?(Hash)

          {
            uri: group,
            name: name_of(graph, group), #group.to_s.split(%r{[/#]}).last.to_s.gsub(/Group$/, ''),
            label: labels_of(graph, group)
          }
        end

        def name_of(graph, subject)
          graph.query([subject, RDF::Vocab::SHACL.name, nil]).first&.object&.value
        end

        def labels_of(graph, subject)
          labels = {}

          graph.query([subject, RDF::RDFS.label, nil]).each do |statement|
            literal = statement.object
            language = Solis::LanguageTag.normalize(literal.language) if literal.is_a?(RDF::Literal)
            next if language.nil?

            labels[language] = literal.value
          end

          labels
        end

        def query
          SPARQL.parse %(
PREFIX sh: <http://www.w3.org/ns/shacl#>
PREFIX rdfv: <http://www.w3.org/1999/02/22-rdf-syntax-ns#>

SELECT ?targetClass ?targetNode ?comment ?className ?attributePath ?attributeName ?attributeDatatype
       ?attributeMinCount ?attributeMaxCount ?attributeOr ?attributeClass
       ?attributeNode ?attributeNodeKind ?attributeComment ?attributeOrder ?attributeGroup ?attributeUniqueLang ?o
WHERE {

  ?s a sh:NodeShape;
     sh:targetClass ?targetClass ;
     sh:node ?targetNode ;
     sh:description ?comment  ;
     sh:name        ?className .
     OPTIONAL{ ?s sh:property ?attributes .
               ?attributes sh:name ?attributeName ;
                           sh:path ?attributePath ;
                           OPTIONAL{ ?attributes sh:datatype ?attributeDatatype } .
                           OPTIONAL{ ?attributes sh:minCount ?attributeMinCount } .
                           OPTIONAL{ ?attributes sh:maxCount ?attributeMaxCount } .
                           OPTIONAL{ ?attributes sh:or       ?attributeOr } .
                           OPTIONAL{ ?attributes sh:class    ?attributeClass } .
                           OPTIONAL{ ?attributes sh:nodeKind ?attributeNodeKind } .
                           OPTIONAL{ ?attributes sh:node     ?attributeNode } .
                           OPTIONAL{ ?attributes sh:description ?attributeComment } .
                           OPTIONAL{ ?attributes sh:order ?attributeOrder } .
                           OPTIONAL{ ?attributes sh:group ?attributeGroup } .
                           OPTIONAL{ ?attributes sh:uniqueLang ?attributeUniqueLang } .
     }.
}
)
        end

        def add_missing_attributes(shapes)
          shapes.each do |shape|
            if shape[1].is_a?(Hash)
              graph_name = shape[1][:target_class].value.split(shape[1][:target_class].path).first
              attributes = shape[1][:attributes]
              unless attributes.key?('id')
                if shape[1][:target_class] == shape[1][:target_node]
                  attributes['id'] = {
                    "path": "#{graph_name}/id",
                    "datatype_rdf": "http://www.w3.org/2001/XMLSchema#string",
                    "datatype": "string",
                    "mincount": 1,
                    "maxcount": 1,
                    "order": nil,
                    "group": nil,
                    "node": nil,
                    "node_kind": nil,
                    "class": nil,
                    "comment": RDF::Literal.new("UUID", datatype: RDF::XSD.string)
                  }

                  shape[1][:attributes] = attributes
                end
              end
            end
          end
          shapes
        end
      end

      parse_graph(graph)
    end
  end
end