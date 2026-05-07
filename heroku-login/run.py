"""Loomal Use Case 2 — Autonomous TOTP login.

Discovers the matching credential dynamically from the vault by matching
the LOGIN_URL against vault entries' metadata.uri. Generates a live TOTP
code, then drives the browser through email → password → TOTP → dashboard.
"""

from __future__ import annotations

import asyncio
import json
import os
from urllib.parse import urlparse

from dotenv import load_dotenv

from browser_use import Agent, ChatOpenAI, Tools
from browser_use.browser.profile import BrowserProfile
from browser_use.mcp.client import MCPClient


load_dotenv()

LOGIN_URL      = os.environ.get("LOGIN_URL", "https://id.heroku.com/login")
MODEL_PROVIDER = os.environ.get("MODEL_PROVIDER", "openai").lower()


def build_llm():
    if MODEL_PROVIDER == "openai":
        return ChatOpenAI(model="gpt-4o", temperature=0.0)
    if MODEL_PROVIDER == "anthropic":
        from browser_use import ChatAnthropic
        return ChatAnthropic(model="claude-sonnet-4-5", temperature=0.0)
    raise ValueError(f"Unknown MODEL_PROVIDER={MODEL_PROVIDER!r}")


async def _call_mcp(client: MCPClient, tool: str, **args) -> dict:
    result = await client.session.call_tool(tool, args)
    for block in result.content:
        text = getattr(block, "text", None)
        if text:
            try:
                return json.loads(text)
            except json.JSONDecodeError:
                continue
    return {}


async def find_credential_for_url(client: MCPClient, login_url: str) -> str:
    """Scan the vault and find a credential matching the login URL.
    Matches by metadata.uri domain, then falls back to name matching."""
    target_domain = urlparse(login_url).netloc.lower().replace("www.", "")
    # Extract the service keyword (e.g. "heroku" from "id.heroku.com")
    parts = target_domain.split(".")
    keyword = parts[-2] if len(parts) >= 2 else parts[0]

    vault = await _call_mcp(client, "vault.list")
    for entry in vault.get("credentials", []):
        name = (entry.get("name") or "").lower()
        meta = entry.get("metadata") or {}
        uri  = (meta.get("uri") or "").lower()
        issuer = (meta.get("totpIssuer") or "").lower()

        if any(keyword in s for s in [name, uri, issuer]):
            return entry["name"]

    raise RuntimeError(
        f"No credential found in vault matching '{keyword}' "
        f"(from {login_url}). Store one with '{keyword}' in the name, "
        "metadata.uri, or metadata.totpIssuer."
    )


async def fetch_loomal_context(client: MCPClient) -> tuple[dict, dict]:
    me = await _call_mcp(client, "identity.whoami")

    vault_key = await find_credential_for_url(client, LOGIN_URL)
    full = await _call_mcp(client, "vault.get", name=vault_key)
    data = full.get("data", {})
    meta = full.get("metadata", {})

    email = (data.get("email") or data.get("username")
             or meta.get("username") or meta.get("email") or "")

    # Only email + password as sensitive_data (pre-fetched, long-lived).
    # TOTP is NOT pre-fetched — it expires in 30s, so the agent must call
    # vault.totp live when it reaches the 2FA screen.
    sensitive_data = {
        "login_email":    email,
        "login_password": data.get("password", ""),
    }
    summary = {
        "agent_email":  me.get("email"),
        "agent_did":    me.get("did"),
        "vault_key":    vault_key,
        "has_totp":     full.get("hasTOTP", False),
    }
    return sensitive_data, summary


async def main() -> None:
    tools = Tools()
    loomal = MCPClient(
        server_name="loomal",
        command="npx",
        args=["-y", "@loomal/mcp"],
        env={"LOOMAL_API_KEY": os.environ["LOOMAL_API_KEY"]},
    )
    await loomal.connect()
    await loomal.register_to_tools(
        tools,
        tool_filter=["identity.whoami", "vault.list", "vault.get", "vault.totp"],
    )

    try:
        print("\n" + "="*60)
        print(" Loomal Use Case 2 — TOTP Login")
        print("="*60)
        print()
        print(f"[1/3] Scanning vault for credential matching {LOGIN_URL}...")
        sensitive_data, summary = await fetch_loomal_context(loomal)
        print(f"      found    : {summary['vault_key']}")
        print(f"      identity : {summary['agent_email']}")
        print(f"      has TOTP : {summary['has_totp']}")
        print()
        print("[2/3] Fetched email + password from vault.get")
        print("      (TOTP will be fetched LIVE when the 2FA screen appears)")
        print()
        print("[3/3] Handing to browser-use agent...")
        print()
        print("="*60)
        print()

        task = (
            f"Log into {LOGIN_URL} and confirm the dashboard loaded. "
            f"When you reach the TOTP / 2FA screen, call vault.totp "
            f"with name='{summary['vault_key']}' to get a fresh 6-digit "
            f"code — enter it immediately (it expires in 30 seconds). "
            f"If a 'Save password' popup appears, dismiss it."
        )

        # Disable Chrome's password manager popups
        profile = BrowserProfile(
            extra_chromium_args=[
                "--disable-save-password-bubble",
                "--disable-features=PasswordManager,PasswordManagerOnboarding,PasswordSaving",
                "--no-default-browser-check",
            ],
            extra_prefs={
                "credentials_enable_service": False,
                "profile.password_manager_enabled": False,
                "profile.password_manager_leak_detection": False,
                "password_manager.enabled": False,
                "autofill.profile_enabled": False,
            },
        )

        llm = build_llm()
        agent = Agent(
            task=task,
            llm=llm,
            tools=tools,
            browser_profile=profile,
            sensitive_data=sensitive_data,
            use_vision=True,
            max_failures=5,
            max_actions_per_step=6,
        )
        history = await agent.run(max_steps=40)

        print("\n==== DONE ====")
        print(history.final_result() or "(no final result)")
    finally:
        await loomal.disconnect()


if __name__ == "__main__":
    asyncio.run(main())
