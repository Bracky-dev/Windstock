// A button, not automatic: mail scanners that open links must not confirm accounts.
document.getElementById("verify-form").addEventListener("submit", async event => {
  event.preventDefault();
  const form = event.target, note = form.querySelector(".acct-error"), button = form.querySelector("button");
  button.disabled = true;
  try {
    const res = await fetch("/api/account/verify", { method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: location.hash.slice(1) }) });
    const data = await res.json().catch(() => ({}));
    if (res.ok) {
      form.innerHTML = 'Confirmed! You can now <a class="acct-link" href="/account">sign in</a> and play.';
      return;
    }
    note.textContent = data.error || "Something went wrong.";
  } catch (e) {
    note.textContent = "Couldn't reach the server.";
  }
  button.disabled = false;
});
