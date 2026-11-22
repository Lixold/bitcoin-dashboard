// MIT License — Copyright (c) 2026 Lixold
//
// Reads the three machine-readable blocks of PRIVACY.md. The format is the
// one that file documents under "Format"; a block that does not follow it
// is a failure of the gate, not something to guess around.

const HOST_CELL = /^`([a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+)`$/;
const COMPONENT = /^(?:app|workers\/[a-z0-9_-]+|tools\/[a-z0-9_-]+)$/;
const BOX_CELL = /^`([A-Za-z0-9_]+)`$/;

/**
 * @param {string} markdown
 * @param {string} name
 * @returns {string[][]} the cells of every entry row, header and separator
 *   dropped
 */
function tableRows(markdown, name) {
  const block = new RegExp(
    `^<!-- ${name}:begin -->$([\\s\\S]*?)^<!-- ${name}:end -->$`,
    "m",
  ).exec(markdown);
  if (!block) throw new Error(`PRIVACY.md has no ${name} block`);
  return block[1]
    .split("\n")
    .filter((line) => line.trim().startsWith("|"))
    .slice(2)
    .map((line) =>
      line
        .trim()
        .replace(/^\||\|$/g, "")
        .split("|")
        .map((cell) => cell.trim()),
    );
}

function component(cell, row) {
  const match = /^`([^`]+)`$/.exec(cell);
  if (!match || !COMPONENT.test(match[1])) {
    throw new Error(`PRIVACY.md: unparseable component "${cell}" in ${row}`);
  }
  return match[1];
}

function host(cell, row) {
  const match = HOST_CELL.exec(cell);
  if (!match) throw new Error(`PRIVACY.md: unparseable host "${cell}" in ${row}`);
  return match[1];
}

/**
 * @param {string} markdown the content of PRIVACY.md
 * @returns {{
 *   allowlist: { host: string, component: string }[],
 *   namedOnly: { host: string, components: string[] }[],
 *   boxes: string[],
 * }}
 */
export function parsePrivacy(markdown) {
  const allowlist = tableRows(markdown, "allowlist").map((cells) => {
    const row = cells.join(" | ");
    return { host: host(cells[0], row), component: component(cells[1], row) };
  });
  const namedOnly = tableRows(markdown, "named-only").map((cells) => {
    const row = cells.join(" | ");
    return {
      host: host(cells[0], row),
      components: cells[1].split(", ").map((c) => component(c, row)),
    };
  });
  const boxes = tableRows(markdown, "boxes").map((cells) => {
    const match = BOX_CELL.exec(cells[0]);
    if (!match) {
      throw new Error(`PRIVACY.md: unparseable box "${cells[0]}"`);
    }
    return match[1];
  });
  return { allowlist, namedOnly, boxes };
}
