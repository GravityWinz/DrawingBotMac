const fs = require("node:fs");
const { Resvg } = require("@resvg/resvg-js");

const [input, output, width] = process.argv.slice(2);
const svg = fs.readFileSync(input, "utf8").replace(
  /(<rect x="0" y="0" width="100%" height="100%" fill=")#fffdf8(" stroke="none" \/>)/,
  "$1#ffffff$2",
);
const renderer = new Resvg(svg, {
  background: "white",
  fitTo: { mode: "width", value: Number(width) },
});
fs.writeFileSync(output, renderer.render().asPng());
