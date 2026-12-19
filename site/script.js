// Points the download links at the files of the latest release. Without it (or when GitHub's API
// does not answer) they open the release page.
(async () => {
  const response = await fetch('https://api.github.com/repos/rrgmc/midibt-home/releases/latest');
  if (!response.ok) return;
  const { tag_name: tag, assets } = await response.json();
  document.getElementById('version').textContent = tag;
  for (const link of document.querySelectorAll('[data-file]')) {
    const asset = assets.find(({ name }) => name.endsWith(link.dataset.file));
    if (!asset) continue;
    link.href = asset.browser_download_url;
    const size = document.createElement('span');
    size.textContent = `${Math.round(asset.size / 1e6)} MB`;
    link.append(size);
  }
})().catch(() => {});
