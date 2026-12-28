require "json"
require "yaml"

# Crystal's response output may still hold earlier body bytes in its private
# buffer without having sent headers yet. Expose that state so a later render
# does not declare a length for only the final String.
class HTTP::Server::Response::Output
  def action_controller_unwritten? : Bool
    @out_count == 0 && !response.wrote_headers?
  end
end

module ActionController::Responders
  # standard response codes
  STATUS_CODES = {
    # 1xx informational
    continue:            100,
    switching_protocols: 101,
    processing:          102,

    # 2xx success
    ok:                            200,
    created:                       201,
    accepted:                      202,
    non_authoritative_information: 203,
    no_content:                    204,
    reset_content:                 205,
    partial_content:               206,
    multi_status:                  207,
    already_reported:              208,
    im_used:                       226,

    # 4xx client error
    bad_request:                     400,
    unauthorized:                    401,
    payment_required:                402,
    forbidden:                       403,
    not_found:                       404,
    method_not_allowed:              405,
    not_acceptable:                  406,
    proxy_authentication_required:   407,
    request_timeout:                 408,
    conflict:                        409,
    gone:                            410,
    length_required:                 411,
    precondition_failed:             412,
    payload_too_large:               413,
    uri_too_long:                    414,
    unsupported_media_type:          415,
    range_not_satisfiable:           416,
    expectation_failed:              417,
    misdirected_request:             421,
    unprocessable_entity:            422,
    locked:                          423,
    failed_dependency:               424,
    upgrade_required:                426,
    precondition_required:           428,
    too_many_requests:               429,
    request_header_fields_too_large: 431,
    unavailable_for_legal_reasons:   451,

    # 5xx server error
    internal_server_error:           500,
    not_implemented:                 501,
    bad_gateway:                     502,
    service_unavailable:             503,
    gateway_timeout:                 504,
    http_version_not_supported:      505,
    variant_also_negotiates:         506,
    insufficient_storage:            507,
    loop_detected:                   508,
    not_extended:                    510,
    network_authentication_required: 511,
  }

  # codes to use when redirecting
  REDIRECTION_CODES = {
    # 3xx redirection
    multiple_choices:   300,
    moved_permanently:  301,
    found:              302,
    see_other:          303,
    not_modified:       304,
    use_proxy:          305,
    temporary_redirect: 307,
    permanent_redirect: 308,
  }

  # common response mime types
  MIME_TYPES = {
    binary: "application/octet-stream",
    json:   "application/json",
    xml:    "application/xml",
    text:   "text/plain",
    html:   "text/html",
    yaml:   "text/yaml",
  }

  # A String is already the complete response body. Crystal's HTTP response
  # switches to chunked transfer when a write reaches its output buffer size;
  # supplying the known length avoids that work for large bodies. Leave custom
  # output wrappers and explicit framing headers in control of their own bytes.
  def self.write_string(response : HTTP::Server::Response, body : String) : Nil
    status = response.status
    output = response.output
    if output.is_a?(HTTP::Server::Response::Output) &&
       body.bytesize >= output.buffer_size && output.action_controller_unwritten? &&
       !response.headers.has_key?("Content-Length") &&
       !response.headers.has_key?("Transfer-Encoding") &&
       !status.not_modified? && !status.no_content? && !status.informational?
      response.content_length = body.bytesize
    end
    body.to_s(response)
  end

  # used to stream a response back to the user, serializing directly to the IO
  #
  # the content type is set appropriately based on the response type
  #
  # a call to render implicitly executes a `return` as the response has been written to the client
  #
  # you should only use render with the Macro DSL
  # ```
  # get "/:id", :show do
  #   render json: MyModel.find(route_params["id"])
  # end
  # ```
  macro render(status = :ok, head = nil, json = nil, yaml = nil, xml = nil, html = nil, text = nil, binary = nil, template = nil, partial = nil, layout = nil)
    {% if [head, json, xml, html, yaml, text, binary, template, partial].all?(&.is_a?(Path)) %}
      {{ raise "Render must be called with one of json, xml, html, yaml, text, binary, template, partial" }}
    {% end %}

    %response = @__context__.response
    %ret_val = {{ json || yaml || xml || html || text || binary || template || partial }}
    {% sole_body = [json, yaml, xml, html, text, binary, template, partial].select { |value| !value.nil? }.size == 1 %}

    {% if status.is_a?(SymbolLiteral) %}
      %response.status_code = {{ STATUS_CODES[status] || REDIRECTION_CODES[status] }}
    {% else %}
      %response.status_code = ({{ status }}).to_i
    {% end %}

    %ctype = %response.headers["Content-Type"]?

    %session = @__session__
    %session.encode(%response.cookies) if %session && %session.modified?

    {% unless json.nil? %}
      %response.content_type = {{ MIME_TYPES[:json] }} unless %ctype
      unless @__head_request__
        %json = %ret_val
        if %json.is_a?(String)
          {% if sole_body %}
            ActionController::Responders.write_string(%response, %json)
          {% else %}
            %json.to_s(%response)
          {% end %}
        else
          ActionController::JSONBuffer.serialize(%response, %json)
        end
      end
    {% end %}

    {% unless yaml.nil? %}
      %response.content_type = {{ MIME_TYPES[:yaml] }} unless %ctype
      unless @__head_request__
        %yaml = ({{ yaml }})
        if %yaml.is_a?(String)
          {% if sole_body %}
            ActionController::Responders.write_string(%response, %yaml)
          {% else %}
            %yaml.to_s(%response)
          {% end %}
        else
          %yaml.to_yaml(%response)
        end
      end
    {% end %}

    {% unless xml.nil? %}
      %response.content_type = {{ MIME_TYPES[:xml] }} unless %ctype
      unless @__head_request__
        %xml = ({{ xml }})
        {% if sole_body %}
          if %xml.is_a?(String)
            ActionController::Responders.write_string(%response, %xml)
          else
            %xml.to_s(%response)
          end
        {% else %}
          %xml.to_s(%response)
        {% end %}
      end
    {% end %}

    {% unless html.nil? %}
      %response.content_type = {{ MIME_TYPES[:html] }} unless %ctype
      unless @__head_request__
        %html = ({{ html }})
        {% if sole_body %}
          if %html.is_a?(String)
            ActionController::Responders.write_string(%response, %html)
          else
            %html.to_s(%response)
          end
        {% else %}
          %html.to_s(%response)
        {% end %}
      end
    {% end %}

    {% unless text.nil? %}
      %response.content_type = {{ MIME_TYPES[:text] }} unless %ctype
      unless @__head_request__
        %text = ({{ text }})
        {% if sole_body %}
          if %text.is_a?(String)
            ActionController::Responders.write_string(%response, %text)
          else
            %text.to_s(%response)
          end
        {% else %}
          %text.to_s(%response)
        {% end %}
      end
    {% end %}

    {% unless binary.nil? %}
      %response.content_type = {{ MIME_TYPES[:binary] }} unless %ctype
      unless @__head_request__
        %binary = ({{ binary }})
        {% if sole_body %}
          if %binary.is_a?(String)
            ActionController::Responders.write_string(%response, %binary)
          else
            %binary.to_s(%response)
          end
        {% else %}
          %binary.to_s(%response)
        {% end %}
      end
    {% end %}

    {% unless template.nil? %}
      %response.content_type = {{ MIME_TYPES[:html] }} unless %ctype
      {% if layout %}
        template({{ template }}, layout: {{ layout }}, io: %response) unless @__head_request__
      {% else %}
        template({{ template }}, io: %response) unless @__head_request__
      {% end %}
    {% end %}

    {% unless partial.nil? %}
      %response.content_type = {{ MIME_TYPES[:html] }} unless %ctype
      template(partial: {{ partial }}, io: %response) unless @__head_request__
    {% end %}

    @__render_called__ = true
    return %ret_val
  end

  # only sends the header, no content to be sent.
  #
  # you should only use render with the Macro DSL
  # ```
  # delete "/:id", :destroy do
  #   MyModel.find(route_params["id"]).destroy
  #   head HTTP::Status::ACCEPTED
  # end
  # ```
  macro head(status)
    render({{ status }}, true)
  end

  # redirects the browser to a new route
  #
  # you should only use render with the Macro DSL
  # ```
  # patch "/:id", :update do
  #   redirect_to "/#{params["id"]}"
  # end
  # ```
  macro redirect_to(path, status = :found)
    %response = @__context__.response

    %session = @__session__
    %session.encode(%response.cookies) if %session && %session.modified?

    {% if status.is_a?(SymbolLiteral) %}
      %response.status_code = {{ REDIRECTION_CODES[status] }}
    {% else %}
      %response.status_code = ({{ status }}).to_i
    {% end %}

    %response.headers["Location"] = {{ path }}
    @__render_called__ = true
    return
  end

  # uses the content-type header to respond in the appropriate format
  #
  # you should only use render with the Macro DSL
  # ```
  # get "/:id", :show do
  #   model = MyModel.find(route_params["id"])
  #
  #   respond_with do
  #     text model # calls to_s(response) on the object passed
  #     json model # calls to_json(response) on the object passed
  #     xml do     # can provide a block to perform additional processing too
  #       str = "<set_var>#{model.build_xml}</set_var>"
  #       XML.parse(str)
  #     end
  #   end
  # end
  # ```
  macro respond_with(status = :ok, &block)
    %resp = ::ActionController::Responders::SelectResponse.new(response, accepts_formats, @__head_request__)
    %resp.responses do
      {{ block.body }}
    end

    %response = @__context__.response
    {% if status != :ok || status != 200 %}
      {% if status.is_a?(SymbolLiteral) %}
        %response.status_code = {{ STATUS_CODES[status] }}
      {% else %}
        %response.status_code = ({{ status }}).to_i
      {% end %}
    {% end %}

    %session = @__session__
    %session.encode(%response.cookies) if %session && %session.modified?

    %resp.build_response
    @__render_called__ = true
    return
  end

  # :nodoc:
  ACCEPT_SEPARATOR_REGEX = /,\s*/

  # Extracts the mime types from the Accept header
  #
  # Scanned by hand rather than `split(";").flat_map(&.split(ACCEPT_SEPARATOR_REGEX)...)`.
  # Every route that negotiates a content type runs this on every request, and
  # the regex plus the intermediate arrays it built dominated the cost.
  # Behaviour is unchanged, including that only a comma consumes the whitespace
  # that follows it. A type weighted `q=0` is not acceptable (RFC 9110
  # §12.4.2), so it is dropped rather than negotiated for.
  def accepts_formats : Array(String)
    formats = [] of String
    accept = request.headers["Accept"]?
    return formats if accept.nil? || accept.empty?

    start = 0
    index = 0
    size = accept.bytesize
    pending = nil

    while index <= size
      byte = index == size ? 0_u8 : accept.byte_at(index)
      if index == size || byte == ';'.ord || byte == ','.ord
        token = accept.byte_slice(start, index - start)
        if token.includes?('/')
          formats << token
          pending = formats.size - 1 unless token.includes?('=')
        elsif pending && zero_qvalue?(token)
          formats.delete_at(pending)
          pending = nil
        end

        comma = index != size && byte == ','.ord
        pending = nil if comma
        index += 1
        if comma
          while index < size && accept.byte_at(index).unsafe_chr.ascii_whitespace?
            index += 1
          end
        end
        start = index
      else
        index += 1
      end
    end

    formats
  end

  # Whether an `Accept` parameter token is a `q` weight of zero, in any of
  # the spellings RFC 9110 §12.4.2 allows (`q=0`, `q=0.0`, `q=0.000`).
  private def zero_qvalue?(token : String) : Bool
    name, equals, value = token.partition('=')
    return false if equals.empty?
    return false unless name.strip.compare("q", case_insensitive: true) == 0

    q = value.strip.to_f?
    !q.nil? && q == 0.0
  end

  # :nodoc:
  # Helper class for selecting the response to render / execute
  class SelectResponse
    def initialize(@response : HTTP::Server::Response, formats, @head_request : Bool)
      @accepts = SelectResponse.accepts(formats)
      @options = {} of Symbol => Proc(IO, Nil)
    end

    @accepts : Hash(Symbol, String)
    getter options

    # Build a list of possible responses to the request
    def responses(&)
      with self yield
    end

    macro html(obj = nil, &block : IO -> Nil)
      {% if block.is_a?(Nop) %}
        options[:html] = ->(io : IO){ ({{ obj }}).to_s(io) }
      {% else %}
        options[:html] = ->(io : IO){
          ({{ block.body }}).to_s(io)
        }
      {% end %}
    end

    macro xml(obj = nil, &block : IO -> Nil)
      {% if block.is_a?(Nop) %}
        options[:xml] = ->(io : IO){ ({{ obj }}).to_s(io) }
      {% else %}
        options[:xml] = ->(io : IO){
          ({{ block.body }}).to_s(io)
        }
      {% end %}
    end

    macro json(obj = nil, &block : IO -> Nil)
      {% if block.is_a?(Nop) %}
        options[:json] = ->(io : IO){
          output = {{ obj }}
          {% if obj.is_a?(String) %}
            output.to_s(io)
          {% else %}
            ActionController::JSONBuffer.serialize(io, output)
          {% end %}
        }
      {% else %}
        options[:json] = ->(io : IO){
          output = ({{ block.body }})
          if output.is_a?(String)
            output.to_s(io)
          else
            ActionController::JSONBuffer.serialize(io, output)
          end
        }
      {% end %}
    end

    macro yaml(obj = nil, &block : IO -> Nil)
      {% if block.is_a?(Nop) %}
        options[:yaml] = ->(io : IO){
          output = {{ obj }}
          {% if obj.is_a?(String) %}
            output.to_s(io)
          {% else %}
            output.to_yaml(io)
          {% end %}
        }
      {% else %}
        output = ({{ block.body }})
        if output.is_a?(String)
          output.to_s(io)
        else
          output.to_yaml(io)
        end
      {% end %}
    end

    macro text(obj = nil, &block : IO -> Nil)
      {% if block.is_a?(Nop) %}
        options[:text] = ->(io : IO){ ({{ obj }}).to_s(io) }
      {% else %}
        options[:text] = ->(io : IO){
          ({{ block.body }}).to_s(io)
        }
      {% end %}
    end

    macro binary(obj = nil, &block : IO -> Nil)
      {% if block.is_a?(Nop) %}
        options[:binary] = ->(io : IO){ ({{ obj }}).to_s(io) }
      {% else %}
        options[:binary] = ->(io : IO){
          ({{ block.body }}).to_s(io)
        }
      {% end %}
    end

    # Respond appropriately
    def build_response
      found = nil

      # Search for the first acceptable format
      if !@accepts.empty?
        @accepts.each do |response_format, mime|
          option = @options[response_format]?
          if option
            @response.content_type = mime
            found = option
            break
          end
        end

        if found
          found.call(@response) unless @head_request
        else
          @response.status_code = 406 # not acceptable
        end
      else
        # If no format requested then default to the first format specified
        opt = @options.first
        format = opt[0]
        @response.content_type = MIME_TYPES[format]
        opt[1].call(@response) unless @head_request
      end
    end

    ACCEPTED_FORMATS = {
      "text/html":                :html,
      "application/xml":          :xml,
      "text/xml":                 :xml,
      "application/json":         :json,
      "text/plain":               :text,
      "application/octet-stream": :binary,
      "text/yaml":                :yaml,
      "text/x-yaml":              :yaml,
      "application/yaml":         :yaml,
      "application/x-yaml":       :yaml,
    }

    # Creates an ordered list of supported formats with requested mime types
    def self.accepts(accepts_formats)
      formats = {} of Symbol => String
      accepts_formats.each do |format|
        data_type = ACCEPTED_FORMATS[format]?
        if data_type && formats[data_type]?.nil?
          formats[data_type] = format
        end
      end
      formats
    end
  end
end
