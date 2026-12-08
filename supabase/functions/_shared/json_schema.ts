// For the tests only: the part of JSON Schema (2020-12) that the shared
// admin contract's schemas use, so an answer can be checked against them
// with no package. Every keyword the contract uses is handled; a keyword
// this doesn't know fails the check instead of passing unseen.

type Schema = Record<string, unknown>;

const KNOWN = new Set([
  "$schema", "$defs", "$ref", "type", "required", "additionalProperties", "properties",
  "pattern", "enum", "const", "minLength", "maxLength", "minimum", "maximum", "default",
  "items", "maxItems", "dependentRequired", "if", "then", "else", "not", "anyOf",
]);

const length = (s: string) => [...s].length;
const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/** The problems with [value] against [schema] ([root] holds the $defs):
 * none when it's valid. */
export function problems(value: unknown, schema: Schema, root: Schema, at = "$"): string[] {
  const out: string[] = [];
  for (const k of Object.keys(schema)) if (!KNOWN.has(k)) out.push(`${at}: unknown keyword ${k}`);
  if (typeof schema.$ref === "string") {
    const name = /^#\/\$defs\/(.+)$/.exec(schema.$ref)?.[1];
    const target = name ? (root.$defs as Record<string, Schema> | undefined)?.[name] : undefined;
    if (!target) return [...out, `${at}: unknown $ref ${schema.$ref}`];
    out.push(...problems(value, target, root, at));
  }
  const t = schema.type;
  if (t !== undefined) {
    const ok = t === "object"
      ? typeof value === "object" && value !== null && !Array.isArray(value)
      : t === "array"
      ? Array.isArray(value)
      : t === "integer"
      ? Number.isInteger(value)
      : t === "string"
      ? typeof value === "string"
      : t === "boolean"
      ? typeof value === "boolean"
      : false;
    if (!ok) return [...out, `${at}: not ${t}`];
  }
  if ("const" in schema && !same(value, schema.const)) out.push(`${at}: not ${JSON.stringify(schema.const)}`);
  if (Array.isArray(schema.enum) && !schema.enum.some((e) => same(e, value))) out.push(`${at}: not in enum`);
  if (typeof value === "string") {
    if (typeof schema.pattern === "string" && !new RegExp(schema.pattern, "u").test(value)) {
      out.push(`${at}: doesn't match ${schema.pattern}`);
    }
    if (typeof schema.minLength === "number" && length(value) < schema.minLength) out.push(`${at}: too short`);
    if (typeof schema.maxLength === "number" && length(value) > schema.maxLength) out.push(`${at}: too long`);
  }
  if (typeof value === "number") {
    if (typeof schema.minimum === "number" && value < schema.minimum) out.push(`${at}: under the minimum`);
    if (typeof schema.maximum === "number" && value > schema.maximum) out.push(`${at}: over the maximum`);
  }
  if (Array.isArray(value)) {
    if (typeof schema.maxItems === "number" && value.length > schema.maxItems) out.push(`${at}: too many items`);
    if (schema.items) value.forEach((v, i) => out.push(...problems(v, schema.items as Schema, root, `${at}[${i}]`)));
  }
  if (typeof value === "object" && value !== null && !Array.isArray(value)) {
    const obj = value as Record<string, unknown>;
    const props = (schema.properties ?? {}) as Record<string, Schema>;
    for (const r of (schema.required ?? []) as string[]) if (!(r in obj)) out.push(`${at}: no ${r}`);
    for (const [k, v] of Object.entries(obj)) {
      if (k in props) out.push(...problems(v, props[k], root, `${at}.${k}`));
      else if (schema.additionalProperties === false) out.push(`${at}: unexpected ${k}`);
    }
    const dep = (schema.dependentRequired ?? {}) as Record<string, string[]>;
    for (const [k, needs] of Object.entries(dep)) {
      if (k in obj) for (const n of needs) if (!(n in obj)) out.push(`${at}: ${k} without ${n}`);
    }
  }
  if (schema.if) {
    const branch = problems(value, schema.if as Schema, root, at).length === 0 ? schema.then : schema.else;
    if (branch) out.push(...problems(value, branch as Schema, root, at));
  }
  if (schema.not && problems(value, schema.not as Schema, root, at).length === 0) out.push(`${at}: matches not`);
  if (Array.isArray(schema.anyOf) && !schema.anyOf.some((s) => problems(value, s, root, at).length === 0)) {
    out.push(`${at}: matches none of anyOf`);
  }
  return out;
}
