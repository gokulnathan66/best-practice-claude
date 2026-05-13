# LangChain Production Notes

## MCP Tool Adapter Integration

```python
from langchain_mcp_adapters.client import MultiServerMCPClient

client = MultiServerMCPClient({
    "my-mcp-server": {
        "url": "https://mcp.example.com/mcp",
        "transport": "streamable_http",
        "headers": {
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
        }
    }
})

tools = await client.get_tools()
```

## Converting LangChain Tools to Bedrock Format

```python
def extract_schema(tool) -> dict:
    if hasattr(tool, 'args_schema') and hasattr(tool.args_schema, 'model_json_schema'):
        return tool.args_schema.model_json_schema()
    return {"type": "object", "properties": {}, "required": []}

bedrock_tool = {
    "toolSpec": {
        "name": tool.name,
        "description": tool.description,
        "inputSchema": {"json": extract_schema(tool)}
    }
}
```

## Key Packages
```
langchain>=1.0.0
langchain-aws>=1.0.0
langchain-mcp-adapters>=0.1.9,<0.2.0
langchain-text-splitters>=0.3.4
```

## Pattern Notes
- Tools from `MultiServerMCPClient.get_tools()` implement `.ainvoke(args_dict)` interface
- Tool `args_schema` is a Pydantic v2 model — use `model_json_schema()` not `schema()`
- When wrapping tools (e.g., for param injection), implement both `ainvoke` and `invoke` to handle sync callers
