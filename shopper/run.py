"""Loomal autonomous shopper — browser-use edition.

Pre-fetches identity + vault values from Loomal MCP, then hands them
to the browser agent via `sensitive_data` placeholders. The LLM never
sees or generates personal data — it just references the placeholder
keys (email, card_number, etc.) and browser-use substitutes the real
Loomal value at type-time.

Prompt is pure intent. browser-use tells the model what placeholders
are available automatically.
"""

from __future__ import annotations

import asyncio
import json
import os

from dotenv import load_dotenv

from browser_use import Agent, ChatOpenAI, Tools
from browser_use.browser.profile import BrowserProfile
from browser_use.mcp.client import MCPClient


load_dotenv()

STORE_URL = os.environ.get("STORE_URL", "https://demo-store.loomal.ai")
PRODUCT = os.environ.get("TARGET_PRODUCT", "Loomal Hoodie")

# MODEL_PROVIDER picks the LLM family ("openai" or "anthropic"). Each
# provider has its own default model and reads its own API key env var.
MODEL_PROVIDER = os.environ.get("MODEL_PROVIDER", "openai").lower()


def build_llm():
    """Build the LLM based on MODEL_PROVIDER from .env."""
    if MODEL_PROVIDER == "openai":
        return ChatOpenAI(model="gpt-4o", temperature=0.0)
    if MODEL_PROVIDER == "anthropic":
        # Lazy import — only loaded if the user picks Anthropic.
        from browser_use import ChatAnthropic
        return ChatAnthropic(model="claude-sonnet-4-5", temperature=0.0)
    raise ValueError(
        f"Unknown MODEL_PROVIDER={MODEL_PROVIDER!r} (use 'openai' or 'anthropic')"
    )


async def _call_mcp(client: MCPClient, tool: str, **args) -> dict:
    """Call an MCP tool directly via the active ClientSession and return
    the parsed JSON response."""
    result = await client.session.call_tool(tool, args)
    for block in result.content:
        text = getattr(block, "text", None)
        if text:
            try:
                return json.loads(text)
            except json.JSONDecodeError:
                continue
    return {}


async def fetch_loomal_context(client: MCPClient) -> tuple[dict, dict]:
    me   = await _call_mcp(client, "identity.whoami")
    card = (await _call_mcp(client, "vault.get", name="checkout-card")).get("data", {})
    addr = (await _call_mcp(client, "vault.get", name="shipping-address")).get("data", {})

    first, *rest = (addr.get("name") or me.get("name") or "Autonomous Agent").split(" ", 1)
    sensitive_data = {
        "email":       me.get("email", ""),
        "first_name":  first,
        "last_name":   (rest[0] if rest else "Agent"),
        "address":     addr.get("line1", ""),
        "city":        addr.get("city", ""),
        "state":       addr.get("state", ""),
        "postcode":    addr.get("postcode", ""),
        "phone":       addr.get("phone", ""),
        "country":     addr.get("country", "US"),
        "card_number": card.get("number", ""),
        "card_expiry": f"{card.get('expiry_month','')}/{str(card.get('expiry_year',''))[-2:]}",
        "card_cvc":    card.get("cvc", ""),
    }
    summary = {"email": me.get("email"), "did": me.get("did"),
               "vault_used": ["checkout-card", "shipping-address"]}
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
        # Only post-purchase tools — identity/vault data is already pre-fetched
        # into sensitive_data. Giving the agent vault.get causes it to guess
        # wrong key names and fail.
        tool_filter=["identity.sign", "mail.send"],
    )

    try:
        print("\n==> Pre-fetching identity + vault from Loomal MCP...")
        sensitive_data, summary = await fetch_loomal_context(loomal)
        print(f"    email: {summary['email']}")
        print(f"    did:   {summary['did']}")
        print(f"    vault keys: {summary['vault_used']}")
        print()

        task = (
            f"Buy a \"{PRODUCT}\" on {STORE_URL}/shop. "
            f"Complete checkout and email a signed receipt to {summary['email']}."
        )

        profile = BrowserProfile(
            extra_chromium_args=[
                "--disable-features=PasswordManager,PasswordManagerOnboarding,PasswordSaving",
            ],
            extra_prefs={
                "credentials_enable_service": False,
                "profile.password_manager_enabled": False,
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
        history = await agent.run(max_steps=60)

        print("\n==== DONE ====")
        print(history.final_result() or "(no final result)")
    finally:
        await loomal.disconnect()


if __name__ == "__main__":
    asyncio.run(main())
