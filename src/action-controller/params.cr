require "lucky_router"
require "uri"

# Read-only view of the parameters for a request.
# Path captures come first, followed by form fields and query parameters.
struct ActionController::Params
  include Enumerable({String, String})

  getter form_data : URI::Params?
  getter query_params : URI::Params

  {% if LuckyRouter.has_constant?(:CompiledParams) %}
    # Returns read-only path parameters. Use `to_h` for a mutable copy.
    getter route_params : LuckyRouter::CompiledParams
  {% else %}
    # Path parameters from versions of LuckyRouter with hash-based matches.
    getter route_params : Hash(String, String)
  {% end %}

  def initialize(@route_params, @form_data, @query_params)
  end

  # Returns the first value in request parameter order.
  def []?(name) : String?
    @route_params[name]? || @form_data.try(&.[]?(name)) || @query_params[name]?
  end

  def [](name) : String
    fetch(name) { raise KeyError.new("Missing param name: #{name.inspect}") }
  end

  def fetch(name, default)
    self[name]? || default
  end

  def fetch(name, &)
    self[name]? || yield name
  end

  # Returns a fresh array with every value for *name* in request parameter order.
  def fetch_all(name) : Array(String)
    values = [] of String
    if value = @route_params[name]?
      values << value
    end
    if (form = @form_data) && form.has_key?(name)
      values.concat(form.fetch_all(name))
    end
    values.concat(@query_params.fetch_all(name)) if @query_params.has_key?(name)
    values
  end

  def has_key?(name) : Bool
    @route_params.has_key?(name) || (@form_data.try(&.has_key?(name)) || false) || @query_params.has_key?(name)
  end

  def empty? : Bool
    @route_params.empty? && (@form_data.try(&.empty?) != false) && @query_params.empty?
  end

  def each(& : {String, String} ->) : Nil
    @route_params.each { |pair| yield pair }
    if form = @form_data
      form.each { |pair| yield pair }
    end
    @query_params.each { |pair| yield pair }
  end

  # Returns an independently mutable collection with all repeated values.
  def to_uri_params : URI::Params
    values = {} of String => Array(String)
    each do |name, value|
      values.put_if_absent(name) { [] of String } << value
    end
    URI::Params.new(values)
  end

  def to_s(*, space_to_plus : Bool = true) : String
    String.build { |io| to_s(io, space_to_plus: space_to_plus) }
  end

  def to_s(io : IO, *, space_to_plus : Bool = true) : Nil
    URI::Params.build(io, space_to_plus: space_to_plus) do |builder|
      each { |name, value| builder.add(name, value) }
    end
  end
end
