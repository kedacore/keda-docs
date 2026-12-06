// Prettier plugin that prints Markdown tables in compact form, e.g.
//
//   | Name | Default |
//   | --- | --- |
//   | `pollingInterval` | `30` |
//
// Prettier pads every cell to align columns, so editing a single cell can
// rewrite the whole table. Compact tables keep diffs limited to the edited row.
import * as markdown from "prettier/plugins/markdown";
import { doc } from "prettier";

const { printDocToString } = doc.printer;
const { breakParent, hardlineWithoutBreakParent, join } = doc.builders;
const mdastPrinter = markdown.printers.mdast;

export const parsers = {
  markdown: markdown.parsers.markdown,
};

export const printers = {
  mdast: {
    ...mdastPrinter,
    print(path, options, print) {
      if (path.node.type !== "table") {
        return mdastPrinter.print(path, options, print);
      }
      return printCompactTable(path, options, print);
    },
  },
};

function printCompactTable(path, options, print) {
  const [header, ...body] = path.map(
    () =>
      path.map(() => printDocToString(print(), options).formatted, "children"),
    "children",
  );
  const delimiter = header.map((_, index) =>
    printDelimiter(path.node.align[index]),
  );
  const rows = [header, delimiter, ...body].map(printRow);
  return [breakParent, join(hardlineWithoutBreakParent, rows)];
}

function printDelimiter(align) {
  switch (align) {
    case "left":
      return ":---";
    case "right":
      return "---:";
    case "center":
      return ":---:";
    default:
      return "---";
  }
}

function printRow(cells) {
  return `|${cells.map((cell) => (cell === "" ? " " : ` ${cell} `)).join("|")}|`;
}
