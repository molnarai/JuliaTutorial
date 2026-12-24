-- Pandoc Lua filter: Markdown (docs/) -> DokuWiki.
--   * ```mermaid blocks become <mermaid>...</mermaid> (DokuWiki "mermaid" plugin)
--   * links to other .md files become internal wiki links in the target namespace
--   * $...$ and $$...$$ are written verbatim (DokuWiki "mathjax" plugin)
local namespace = os.getenv("DOKUWIKI_NAMESPACE") or "julia"

function CodeBlock(el)
  if el.classes[1] == "mermaid" then
    return pandoc.RawBlock("dokuwiki", "<mermaid>\n" .. el.text .. "\n</mermaid>")
  end
end

function Link(el)
  local target = el.target
  if target:match("^%a[%w+.-]*:") or target:match("^#") then
    return nil                                  -- absolute URL or same-page anchor
  end
  local path, anchor = target:match("^([^#]+)%.md(#?.*)$")
  if path then
    local page = path:gsub("^%./", ""):gsub("/", ":"):lower()
    if page == "_index" then page = "start" end
    el.target = namespace .. ":" .. page .. anchor
    return el
  end
end

function Math(el)
  local d = el.mathtype == "DisplayMath" and "$$" or "$"
  return pandoc.RawInline("dokuwiki", d .. el.text .. d)
end
