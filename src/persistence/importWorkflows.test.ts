import { readFile } from "node:fs/promises";
import { describe, expect, it } from "vitest";

describe("manual data import workflows", () => {
  it("imports the uploaded quäldich GeoJSON with the compiled package command", async () => {
    const workflow = await readFile(".github/workflows/import-quaeldich.yml", "utf8");
    const packageJson = await readFile("package.json", "utf8");
    expect(workflow).toContain("npm run import:quaeldich:dist");
    expect(workflow).toContain("/opt/staza/data/quaeldich-sample.geojson");
    expect(workflow).toContain("--snapshot /import-source/quaeldich-sample.geojson");
    expect(workflow).toContain('if [ ! -s "$snapshot_file" ]');
    expect(workflow.match(/compose run/g)).toHaveLength(2);
    expect(workflow.match(/<\/dev\/null/g)).toHaveLength(2);
    expect(workflow).not.toContain("dry_run");
    expect(workflow).not.toContain("--dry-run");
    expect(packageJson).toContain('"import:quaeldich:dist": "node dist/persistence/importQuaeldichPasses.js"');
  });
});
