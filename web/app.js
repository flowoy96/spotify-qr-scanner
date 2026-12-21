const $ = (id) => document.getElementById(id);
const canvas = document.createElement("canvas");
const context = canvas.getContext("2d", { willReadFrequently: true });
let stream = null;

// Nur Spotify-Songs werden akzeptiert, alle anderen Codes werden ignoriert.
function spotifyUri(text) {
  const match = text.trim().match(
    /^(?:spotify:track:|https:\/\/open\.spotify\.com\/(?:intl-[a-z-]+\/)?track\/)([A-Za-z0-9]{22})(?:[?#].*)?$/);
  return match ? `spotify:track:${match[1]}` : null;
}

function decode(source, width, height) {
  const scale = Math.min(1, 1000 / Math.max(width, height));
  canvas.width = Math.round(width * scale);
  canvas.height = Math.round(height * scale);
  context.drawImage(source, 0, 0, canvas.width, canvas.height);
  const image = context.getImageData(0, 0, canvas.width, canvas.height);
  return jsQR(image.data, image.width, image.height)?.data ?? null;
}

function stopCamera() {
  stream?.getTracks().forEach((track) => track.stop());
  stream = null;
  $("video").hidden = true;
}

function found(uri) {
  stopCamera();
  $("status").textContent = "Code erkannt.";
  $("open").href = uri;
  $("open").hidden = false;
  $("next").hidden = false;
  $("start").hidden = true;
  // An die lokale Spotify-App übergeben. Blockiert der Browser das, hilft der Knopf.
  location.href = uri;
}

function scan() {
  if (!stream) return;
  const video = $("video");
  if (video.readyState >= video.HAVE_ENOUGH_DATA) {
    const text = decode(video, video.videoWidth, video.videoHeight);
    const uri = text && spotifyUri(text);
    if (uri) return found(uri);
  }
  setTimeout(scan, 150);
}

async function startCamera() {
  $("open").hidden = $("next").hidden = true;
  if (!navigator.mediaDevices?.getUserMedia) {
    $("status").textContent = "Die Live-Kamera braucht HTTPS. Alternativ den Code fotografieren.";
    return;
  }
  try {
    stopCamera();
    stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: "environment" } });
    $("video").srcObject = stream;
    $("video").hidden = false;
    $("start").hidden = true;
    await $("video").play();
    $("status").textContent = "Code vor die Kamera halten.";
    scan();
  } catch (error) {
    stopCamera();
    $("start").hidden = false;
    $("status").textContent = "Kein Zugriff auf die Kamera. Bitte im Browser erlauben.";
  }
}

$("start").addEventListener("click", startCamera);
$("next").addEventListener("click", startCamera);

$("photo").addEventListener("change", async (event) => {
  const file = event.target.files[0];
  event.target.value = "";
  if (!file) return;
  const image = new Image();
  image.src = URL.createObjectURL(file);
  await image.decode();
  const text = decode(image, image.naturalWidth, image.naturalHeight);
  URL.revokeObjectURL(image.src);
  const uri = text && spotifyUri(text);
  if (uri) found(uri);
  else $("status").textContent = "Kein Spotify-Code erkannt. Bitte noch einmal versuchen.";
});
