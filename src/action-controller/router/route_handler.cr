require "./matcher"

# :nodoc:
class ActionController::Router::RouteHandler
  include HTTP::Handler

  # Used to validate additional endpoints before mutating the router.
  getter registered_routes : Set(Tuple(String, String)) = Set(Tuple(String, String)).new

  {% if LuckyRouter::Matcher(Int32).has_method?(:compile) %}
    @compiled_matcher = Atomic(LuckyRouter::CompiledMatcher(Tuple(Action, Bool))?).new(nil)
    @compile_lock = Mutex.new

    private def compiled_matcher : LuckyRouter::CompiledMatcher(Tuple(Action, Bool))
      if snapshot = @compiled_matcher.get(:acquire)
        return snapshot
      end

      @compile_lock.synchronize do
        snapshot = @compiled_matcher.get(:acquire)
        unless snapshot
          snapshot = @matcher.compile
          @compiled_matcher.set(snapshot, :release)
        end
        snapshot
      end
    end
  {% end %}

  # Build once after registration; direct HTTP handlers also compile lazily
  # before their first lookup. Adding routes invalidates the snapshot.
  def compile_routes : Nil
    {% if LuckyRouter::Matcher(Int32).has_method?(:compile) %}
      compiled_matcher
    {% end %}
  end

  def compiled? : Bool
    {% if LuckyRouter::Matcher(Int32).has_method?(:compile) %}
      !@compiled_matcher.get(:acquire).nil?
    {% else %}
      false
    {% end %}
  end

  def initialize
    @matcher = Matcher(Tuple(Action, Bool)).new
  end

  def search_route(method, req_path, context : HTTP::Server::Context) : Tuple(Action, Bool)?
    if match = match_route(method, req_path)
      context.route_params = match.params
      match.payload
    end
  end

  private def match_route(method : String, path : String)
    {% if LuckyRouter::Matcher(Int32).has_method?(:compile) %}
      compiled_matcher.match(method, path)
    {% else %}
      @matcher.match(method, path)
    {% end %}
  end

  # Routes requests to the appropriate handler
  # Called from HTTP::Server in server.cr
  def call(context : HTTP::Server::Context)
    method = context.request.method
    req_path = context.request.path

    if action = search_route(method, req_path, context)
      process_request(method, req_path, context, action[0], action[1])
    else
      # defined in https://crystal-lang.org/api/latest/HTTP/Handler.html
      call_next(context)
    end
  end

  # We split out the processing of the request for simplified injection of telemetry
  def process_request(method, req_path, context, controller_dispatch, head_request)
    controller_dispatch.call(context, head_request)
  end

  # The paths a route matches, with every segment kept where it's written. Optional (`?:`)
  # segments are added one after another: `/a/?:b/c/?:d` is `/a/c`, `/a/:b/c` and
  # `/a/:b/c/:d`. With `glob: true` a trailing glob (`*:`) is optional too.
  #
  # Each path comes with the name of the first optional segment it leaves out, `nil` for the
  # full path.
  def self.optional_variants(path : String, glob : Bool = false) : Array(Tuple(String, String?))
    parts = path.split('/')
    optional = parts.each_index.select { |index| parts[index].starts_with?("?:") || (glob && parts[index].starts_with?("*:")) }.to_a

    (0..optional.size).map do |count|
      left_out = optional[count..]
      variant = parts.each_with_index.compact_map do |(part, index)|
        next if left_out.includes?(index)
        part.starts_with?("?:") ? part.lchop('?') : part
      end.join('/')
      {variant.presence || "/", left_out.first?.try { |index| parts[index].split(':', 2)[1] }}
    end
  end

  # Adds a route handler to the system
  # Optional segments are expanded consistently with route catalogs and URL helpers.
  def add_route(method : String, path : String, action : Tuple(Action, Bool))
    self.class.optional_variants(path).each { |(variant, _)| add_path(method, variant, action) }
  end

  private def add_path(method : String, path : String, action : Tuple(Action, Bool))
    # Invalidate before mutation, including a registration that raises after
    # LuckyRouter has changed an implicit HEAD alias or an optional variant.
    {% if LuckyRouter::Matcher(Int32).has_method?(:compile) %}
      @compiled_matcher.set(nil, :release)
    {% end %}
    @matcher.add(method, path, action)
    @registered_routes << {method, path}
  end
end
