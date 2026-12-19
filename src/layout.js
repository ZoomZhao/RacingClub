export function trayLayout(count, width, height, gap) {
  let best;
  const minColumns = count >= 2 && width >= 220 ? 2 : 1;
  for (let columns = minColumns; columns <= Math.min(4, count); columns++) {
    const rows = Math.ceil(count / columns);
    const cardWidth = (width - (columns - 1) * gap) / columns;
    const available = (height - (rows - 1) * gap) / rows;
    const unit = Math.min(cardWidth / 2, available);
    const rowHeight = Math.max(44, Math.floor(Math.min(available, cardWidth * .68)));
    const fits = available >= 44;
    if (!best || (fits && !best.fits) || (fits === best.fits && unit > best.unit)) {
      best = { columns, rows, rowHeight, unit, fits };
    }
  }
  return best;
}
