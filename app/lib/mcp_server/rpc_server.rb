module McpServer
  # The server of the gem, with a helpful answer to a call of a tool that it
  # does not offer. A client keeps its tool list as long as it likes, so it can
  # call a tool that a release removed or a setting turned off. The server
  # cannot make it reload the list, but it can name the way out.
  class RpcServer < MCP::Server
    OUTDATED_LIST_HINT =
      'This server does not offer it, so do not retry. The tool list of the client is probably outdated: ' \
        'tell the user to refresh or reconnect the SOLECTRUS connector in the AI client.'.freeze
    private_constant :OUTDATED_LIST_HINT

    private

    def call_tool(request, instrumentation_data:, **)
      super
    rescue RequestHandlerError => e
      raise unless instrumentation_data[:error] == :tool_not_found

      # Only an error with a code of its own brings its text into `message`.
      # Otherwise that says "Invalid params", and the text is left to `data`,
      # which a client need not show.
      raise RequestHandlerError.new(
              "#{e.message}. #{OUTDATED_LIST_HINT}",
              request,
              error_type: e.error_type,
              error_code: JsonRpcHandler::ErrorCode::INVALID_PARAMS,
            )
    end
  end
end
