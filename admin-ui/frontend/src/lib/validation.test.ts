import { describe, expect, it } from "vitest";

import { backendError, GROUP_KEY, isMember, isRedirect, NAME, splitList } from "@/lib/validation";

describe("validation", () => {
  it("accepts names the backend accepts and refuses the rest", () => {
    expect(NAME.test("platform-tools")).toBe(true);
    expect(NAME.test("bad name")).toBe(false);
    expect(NAME.test("x".repeat(65))).toBe(false);
    expect(GROUP_KEY.test("MCP")).toBe(true);
    expect(GROUP_KEY.test("mcp")).toBe(false);
  });

  it("allows only approved backends", () => {
    expect(backendError("mcp-gateway", [])).toBeNull();
    expect(backendError("http://10.20.0.250", ["http://10.20.0.250"])).toBeNull();
    expect(backendError("http://169.254.169.254", ["http://10.20.0.250"])).toMatch(/must be/);
  });

  it("checks members and redirects", () => {
    expect(isMember("jdoe@contoso.example")).toBe(true);
    expect(isMember("00000000-0000-0000-0000-000000000001")).toBe(true);
    expect(isMember("<script>")).toBe(false);
    expect(isRedirect("http://localhost:8400/")).toBe(true);
    expect(isRedirect("http://example.com")).toBe(false);
  });

  it("splits lists on commas and whitespace", () => {
    expect(splitList("a, b\nc  ")).toEqual(["a", "b", "c"]);
  });
});
