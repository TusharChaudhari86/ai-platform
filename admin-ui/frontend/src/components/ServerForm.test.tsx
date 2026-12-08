import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import { ServerForm } from "@/components/ServerForm";

describe("ServerForm", () => {
  it("refuses a bad name and offers only approved backends", async () => {
    const onSave = vi.fn();
    render(<ServerForm name={null} value={null} busy={false} onSave={onSave} onCancel={vi.fn()} groups={["MCP"]} approvedBackends={["http://10.20.0.250"]} />);
    await userEvent.type(screen.getByLabelText(/Server name/), "bad name");
    expect(screen.getByText(/1-64 characters/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Save to config" })).toBeDisabled();
    const options = screen.getAllByRole("option").map((o) => o.textContent);
    expect(options).toEqual(["mcp-gateway", "http://10.20.0.250"]);
  });

  it("saves a valid server with its groups", async () => {
    const onSave = vi.fn();
    render(<ServerForm name={null} value={null} busy={false} onSave={onSave} onCancel={vi.fn()} groups={["MCP"]} approvedBackends={[]} />);
    await userEvent.type(screen.getByLabelText(/Server name/), "github");
    await userEvent.click(screen.getByRole("checkbox", { name: "MCP" }));
    await userEvent.click(screen.getByRole("button", { name: "Save to config" }));
    expect(onSave).toHaveBeenCalledWith("github", { backend: "mcp-gateway", groups: ["MCP"] });
  });
});
