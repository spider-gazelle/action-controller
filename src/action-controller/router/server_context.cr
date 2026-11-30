require "http/server"
require "lucky_router"

class HTTP::Server::Context
  # :nodoc:
  property controller_base : String?

  {% if LuckyRouter.has_constant?(:CompiledParams) %}
    # Returns read-only path parameters. Use `to_h` for a mutable copy.
    property route_params : LuckyRouter::CompiledParams = LuckyRouter::CompiledParams.new
  {% else %}
    # Path parameters from versions of LuckyRouter with hash-based matches.
    property route_params : Hash(String, String) do
      {} of String => String
    end
  {% end %}
end
