// The film on the first screen. The still picture is there first and stays if anything is missing.
// It starts by itself only for people who haven't asked for less motion or less data.
const film = document.querySelector(".hero-film");
const button = document.querySelector("[data-film]");
const calm = matchMedia("(prefers-reduced-motion: reduce)");
const saving = navigator.connection && navigator.connection.saveData;

function play() {
  if (!film.src) film.src = matchMedia("(max-width: 45rem)").matches ? film.dataset.small : film.dataset.large;
  film.play().catch(() => {}); // not allowed to start: the picture stays
}

film.addEventListener("playing", () => { film.classList.add("on"); button.textContent = "Pause footage"; });
film.addEventListener("pause", () => { button.textContent = "Play footage"; });
button.addEventListener("click", () => (film.paused ? play() : film.pause()));
calm.addEventListener("change", () => { if (calm.matches) film.pause(); });
button.hidden = false;
if (!calm.matches && !saving) addEventListener("load", play);
