"""Experimental MCP server for Coinly: proxies to the debug-build HTTP API in
lib/services/dev_api_server.dart over `adb forward`. Needs a debug build of the
app running on a USB-connected phone and `pip install mcp`.

Register (project .mcp.json already does this for Claude Code):
  python3 tool/mcp/coinly_mcp.py
"""
import json
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from mcp.server.mcpserver import MCPServer

PORT = 8765
BASE = f"http://127.0.0.1:{PORT}"
ADB = Path.home() / "Library/Android/sdk/platform-tools/adb"

mcp = MCPServer("coinly", instructions="Read and add transactions in the Coinly app running on the connected phone.")


def _forward():
    # ponytail: re-run every call so a re-plugged phone keeps working; adb is idempotent here.
    subprocess.run([str(ADB), "forward", f"tcp:{PORT}", f"tcp:{PORT}"], capture_output=True)


def _call(method, path, body=None):
    _forward()
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        return json.load(e)
    except (urllib.error.URLError, ConnectionError) as e:
        return {"error": f"Coinly debug build not reachable on the phone ({e}). "
                         "Is a debug build running and the phone plugged in?"}


@mcp.tool()
def list_accounts() -> list | dict:
    """All accounts with current balances."""
    return _call("GET", "/accounts")


@mcp.tool()
def list_categories() -> list | dict:
    """All categories (expense and income) with budgets."""
    return _call("GET", "/categories")


@mcp.tool()
def list_transactions(from_date: str | None = None, to_date: str | None = None,
                      is_expense: bool | None = None, limit: int = 100) -> list | dict:
    """Transactions newest first. Dates are ISO (YYYY-MM-DD)."""
    q = {k: v for k, v in {"from": from_date, "to": to_date, "limit": limit,
                           "is_expense": None if is_expense is None else str(is_expense).lower()}.items()
         if v is not None}
    return _call("GET", "/transactions?" + urllib.parse.urlencode(q))


@mcp.tool()
def add_transaction(title: str, amount: float, category: str, account: str | None = None,
                    date: str | None = None, is_expense: bool = True) -> dict:
    """Add a transaction. category/account are matched by name (see list_categories /
    list_accounts); account defaults to the app's default account; date defaults to now."""
    return _call("POST", "/transactions", {"title": title, "amount": amount, "category": category,
                                           "account": account, "date": date, "is_expense": is_expense})


if __name__ == "__main__":
    mcp.run()
