// Copy buttons for the install and uninstall commands. Nothing else runs on this site.
document.querySelectorAll("[data-copy], [data-copy-text]").forEach((button) => {
  const original = button.innerHTML;
  button.addEventListener("click", async () => {
    const text = button.dataset.copyText ?? document.getElementById(button.dataset.copy).textContent;
    try {
      await navigator.clipboard.writeText(text);
      button.textContent = button.dataset.copyText ? "Copied, Paste in Terminal" : "Copied";
      button.classList.add("done");
    } catch {
      button.textContent = "Select and Copy";
    }
    setTimeout(() => {
      button.innerHTML = original;
      button.classList.remove("done");
    }, 2200);
  });
});
