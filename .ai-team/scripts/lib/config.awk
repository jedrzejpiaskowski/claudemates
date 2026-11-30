# Minimal YAML reader for .ai-team/config.yml.
# Prints the scalar value of the dotted key passed as -v want=<key>.
# Supports 2-space indentation, "key: value" lines, quoted values and inline comments.

function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }

/^[ \t]*#/ || /^[ \t\r]*$/ { next }

{
  match($0, /^ */)
  depth = int(RLENGTH / 2)
  line = substr($0, RLENGTH + 1)
  colon = index(line, ":")
  if (colon == 0) next

  key = trim(substr(line, 1, colon - 1))
  value = trim(substr(line, colon + 1))

  path[depth] = key
  for (i = depth + 1; i < 10; i++) delete path[i]

  full = path[0]
  for (i = 1; i <= depth; i++) full = full "." path[i]

  if (full != want) next

  dq = sprintf("%c", 34)
  sq = sprintf("%c", 39)
  first = substr(value, 1, 1)
  if (first == dq || first == sq) {
    rest = substr(value, 2)
    end = index(rest, first)
    value = (end > 0) ? substr(rest, 1, end - 1) : rest
  } else {
    sub(/[ \t]+#.*$/, "", value)
  }
  print value
  exit
}
