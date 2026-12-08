import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";

import { AdminApp } from "@/components/AdminApp";
import { config, jsonResponse } from "@/test/fixtures";

afterEach(() => vi.restoreAllMocks());

describe("AdminApp", () => {
  it("loads the config and lists the access groups", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValue(jsonResponse(config));
    render(<AdminApp />);
    expect(await screen.findByText("MCP")).toBeInTheDocument();
    expect(screen.getByText("dev")).toBeInTheDocument();
  });

  it("saves a new group and shows the server's refusal", async () => {
    const fetch = vi.spyOn(globalThis, "fetch").mockImplementation(async (_url, init) =>
      init?.method === "PUT" ? jsonResponse({ error: "MCP server x: unknown group NEW" }, 400) : jsonResponse(config),
    );
    render(<AdminApp />);
    await userEvent.click(await screen.findByRole("button", { name: "Add" }));
    await userEvent.type(screen.getByLabelText(/Key/), "NEW");
    await userEvent.type(screen.getByLabelText("Description"), "New group");
    await userEvent.click(screen.getByRole("button", { name: "Save to config" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("unknown group NEW");
    const put = fetch.mock.calls.find(([, init]) => init?.method === "PUT");
    expect(put?.[0]).toBe("/api/config/groups/NEW");
    expect(JSON.parse(String(put?.[1]?.body))).toEqual({ description: "New group", members: [] });
  });

  it("shows a load failure", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValue(jsonResponse({ error: "no session: reload the page" }, 401));
    render(<AdminApp />);
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("reload the page"));
  });
});
