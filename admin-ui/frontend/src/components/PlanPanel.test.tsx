import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";

import { PlanPanel } from "@/components/PlanPanel";
import { jsonResponse, planWithDelete } from "@/test/fixtures";

afterEach(() => vi.restoreAllMocks());

describe("PlanPanel", () => {
  it("needs deletes confirmed before apply, then sends the fingerprint", async () => {
    const fetch = vi.spyOn(globalThis, "fetch").mockImplementation(async (url) =>
      String(url) === "/api/plan" ? jsonResponse(planWithDelete) : jsonResponse({ applied: planWithDelete.changes }),
    );
    const onApplied = vi.fn();
    render(<PlanPanel approvalsRequired={false} onError={vi.fn()} onApplied={onApplied} />);
    await userEvent.click(screen.getByRole("button", { name: "Plan" }));
    expect(await screen.findByText("apis/mcp-echo")).toBeInTheDocument();
    const apply = screen.getByRole("button", { name: "Apply" });
    expect(apply).toBeDisabled();
    await userEvent.click(screen.getByRole("checkbox"));
    await userEvent.click(apply);
    expect(await screen.findByText(/Applied 2 change/)).toBeInTheDocument();
    const body = JSON.parse(String(fetch.mock.calls[1]?.[1]?.body));
    expect(body).toEqual({ fingerprint: planWithDelete.fingerprint, confirm_deletes: true });
    expect(onApplied).toHaveBeenCalled();
  });

  it("offers request and approve when two-step approval is on, and reports errors", async () => {
    vi.spyOn(globalThis, "fetch").mockImplementation(async (url) =>
      String(url) === "/api/plan" ? jsonResponse(planWithDelete) : jsonResponse({ error: "You asked for this change" }, 403),
    );
    const onError = vi.fn();
    render(<PlanPanel approvalsRequired onError={onError} onApplied={vi.fn()} />);
    await userEvent.click(screen.getByRole("button", { name: "Plan" }));
    await userEvent.click(await screen.findByRole("button", { name: "Approve" }));
    expect(onError).toHaveBeenCalledWith("You asked for this change");
  });
});
