# Invalid v1 fixture mutations

Each row starts from [project-v1.json](project-v1.json) and applies a single mutation. Paths are JSON Pointers. The project uses deliberately unavailable generator and preset IDs, plus synthetic engine provenance. The original fixture should load without an engine or catalog lookup. `provenance.assignment` is an opaque strategy ID on read.

| Mutation | Expected outcome |
| --- | --- |
| Set `/projectVersion` to `2` | Reject as an unsupported project version before decoding the payload. |
| Delete `/accepted/input/source/bytesBase64` | Reject missing original image bytes. |
| Set `/accepted/input/source/bytesBase64` to `"!"` | Reject malformed base64. |
| Set `/accepted/input/source/sha256` to 64 zeros | Reject source hash mismatch. |
| Set `/accepted/input/source/widthPx` to `5` | Reject mismatch with actual source dimensions. |
| Set `/accepted/input/source/widthPx` to `8193` | Reject oversized dimension before decoding. |
| Set `/accepted/input/source/orientation` to `0` | Reject invalid orientation. |
| Set `/accepted/input/seed` to `-9007199254740992` | Reject the integer outside the supported exact range. |
| Set `/accepted/input/paper/marginsMm/left` to `94` | Reject margins leaving no drawable width. |
| Set `/accepted/input/pens/1/id` to `"gray"` | Reject duplicate pen IDs. |
| Set `/accepted/strokes/0/penId` to `"missing"` | Reject an unresolved pen reference. |
| Set `/accepted/strokes/1/id` to `"stroke-1"` | Reject duplicate stroke IDs. |
| Set `/accepted/strokes/0/segments` to `[]` | Reject an empty stroke. An empty whole drawing is valid. |
| Set `/accepted/strokes/0/segments/0/2` to the JSON token `1e999` | Reject a nonfinite endpoint resulting from numeric overflow. |
| Set `/accepted/strokes/0/segments/0/2` to `100.5` | Reject an endpoint beyond the paper. |
| Set `/accepted/workingRaster/imageRectPx/x` to `0` | Reject image placement outside the clip. |
| Add a second `"projectVersion"` key | Reject an ambiguous object. |
| Remove the final byte containing a closing brace (and any trailing whitespace) | Reject truncated data. |

For a Sketch Lines submission, start with one pen and resolved settings `{"lineMaxLimit": 240000, "minLineLength": 5, "maxLineLength": 120}` and seed `0`. Its settings schema rejects `lineMaxLimit: -1` (unlimited), `minLineLength: "5"` (string), `maxLineLength: 4` (reversed range), or an extra `lineCount` key (legacy alias). Those are submission checks. Reopening uses the stored settings as historical data and needs no installed generator schema.
