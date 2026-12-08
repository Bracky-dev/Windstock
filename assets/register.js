// Step 1: "Continue with Discord". Step 2 (back from Discord with #token): game username + password.
const token = location.hash.slice(1);
const form = document.getElementById("register-form"), step = document.getElementById("discord-step");
const problem = new URLSearchParams(location.search).get("discord");
if (problem) document.getElementById("discord-error").textContent = problem === "taken"
  ? "That Discord account already has a Windstock account. Sign in instead."
  : "Discord sign-in didn't finish. Try again.";
if (token) { form.hidden = false; step.hidden = true; }
form.addEventListener("submit", async event => {
  event.preventDefault();
  const error = form.querySelector(".acct-error"), button = form.querySelector("button");
  error.textContent = "";
  button.disabled = true;
  try {
    const res = await fetch("/api/account/register/discord", { method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ ...Object.fromEntries(new FormData(form)), token }) });
    const data = await res.json().catch(() => ({}));
    if (res.ok) { location.href = "/account"; return; }
    error.textContent = data.error || "Something went wrong.";
  } catch (e) {
    error.textContent = "Couldn't reach the server.";
  }
  button.disabled = false;
});
