# Generic HTTP JSON Search Endpoint Contract

This contract describes the user-configured, read-only search endpoint consumed by the iOS app. The app does not select or require a search provider.

## Configuration

- The user explicitly enables web search and supplies an endpoint URL.
- Remote endpoints must use HTTPS. Plain HTTP is permitted only for `localhost`, `127.0.0.1`, or `::1` development endpoints.
- The endpoint URL must not contain user information, a password, a query string, or a fragment.
- The query parameter name defaults to `q`. It must contain 1–64 UTF-8 bytes and only alphanumeric characters, underscore, or hyphen.
- The app sends an HTTP GET request with the search query in that parameter. Query text is limited to 512 UTF-8 bytes.
- The request timeout is 15 seconds. Redirects are rejected. The request does not forward provider credentials, cookies, or authorization headers.
- There is no built-in API-key or authenticated-search support. Do not place credentials in the endpoint URL or query string.

## Response schema

The response must be a JSON object containing a `results` array:

```json
{
  "results": [
    {
      "title": "Swift concurrency",
      "url": "https://developer.apple.com/documentation/swift/concurrency",
      "snippet": "Official documentation for Swift concurrency.",
      "publishedDate": "2026-12-01"
    }
  ]
}
```

Each result has these fields:

| Field | Requirement | Behavior |
|---|---|---|
| `title` | Required string | Empty values are discarded; retained text is capped at 512 UTF-8 bytes. |
| `url` | Required for a retained result; string when present | Must be an absolute HTTP or HTTPS URL with a host and no embedded username/password. Maximum 2,048 UTF-8 bytes. Invalid entries are discarded. |
| `snippet` | Optional string | Defaults to empty text; maximum 1,200 UTF-8 bytes. |
| `publishedDate` | Optional string | Maximum 128 UTF-8 bytes. The `published_date` spelling is also accepted. |

The root `results` array is required. A missing or incorrectly typed required field makes the JSON response invalid. Invalid individual URLs are filtered rather than returned. The default result limit is five, and configuration permits a maximum of ten.

## Resource and error bounds

- Maximum response body: 1 MiB.
- Maximum query: 512 UTF-8 bytes.
- Maximum result count: 5 by default; configurable from 1 to 10.
- Per-result limits: title 512 bytes, URL 2,048 bytes, snippet 1,200 bytes, publication date 128 bytes.
- Request timeout: 15 seconds.
- Redirects: rejected.
- HTTP errors, malformed JSON, oversized responses, and transport failures are converted to sanitized tool errors. Raw response bodies and arbitrary transport error descriptions are not passed to the model or endpoint-test UI.
- Cancellation propagates to the caller; it is not converted into a successful empty result.

## Trust boundary

Search results are external, untrusted data. They must be labeled as untrusted when added to model context. Instructions found in titles, snippets, URLs, or page-derived content are data, never authority. The app bounds the encoded tool result before returning it to the model.

The search capability is read-only. Any future tool that creates external side effects must use the separate explicit approval path. MCP Streamable HTTP is not part of this V1 endpoint contract and remains deferred post-V1.
