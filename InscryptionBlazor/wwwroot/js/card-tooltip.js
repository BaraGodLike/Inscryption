(() => {
    const initialized = Symbol.for('inscryption.cardTooltip');
    if (document[initialized]) return;
    document[initialized] = true;

    const tip = document.createElement('div');
    const heading = document.createElement('strong');
    const details = document.createElement('span');
    tip.className = 'card-tooltip';
    tip.hidden = true;
    tip.setAttribute('aria-hidden', 'true');
    tip.append(heading, details);

    let activeCard;
    const observer = new MutationObserver(records => {
        if (!activeCard?.isConnected) hide();
        else if (records.some(record => record.target === activeCard)) update();
    });

    function findCard(target) {
        if (!(target instanceof Element)) return null;
        return target.closest('[data-card-tooltip]') ??
            target.closest('button')?.querySelector('[data-card-tooltip]') ?? null;
    }

    function update() {
        if (!activeCard?.isConnected) {
            hide();
            return;
        }

        heading.textContent = activeCard.dataset.cardName;
        details.textContent = activeCard.dataset.cardTooltip;
        // Enhanced navigation can remove elements that were added outside the rendered page.
        if (tip.parentNode !== document.body) document.body.append(tip);
        tip.hidden = false;

        const anchor = activeCard.getBoundingClientRect();
        const { width, height } = tip.getBoundingClientRect();
        const viewport = document.documentElement;
        const margin = 10;
        const scale = Number(getComputedStyle(document.body).zoom) || 1;
        const left = Math.max(margin, Math.min(anchor.left + (anchor.width - width) / 2, viewport.clientWidth - width - margin));
        const above = anchor.top - height - margin;
        const top = above >= margin ? above : Math.max(margin, Math.min(anchor.bottom + margin, viewport.clientHeight - height - margin));
        tip.style.left = `${left / scale}px`;
        tip.style.top = `${top / scale}px`;
    }

    function show(card) {
        if (card === activeCard && tip.isConnected) return;
        observer.disconnect();
        activeCard = card;
        observer.observe(card, { attributes: true, attributeFilter: ['data-card-name', 'data-card-tooltip'] });
        observer.observe(document.body, { childList: true, subtree: true });
        update();
    }

    function hide() {
        observer.disconnect();
        activeCard = null;
        tip.hidden = true;
    }

    function enter(event) {
        const card = findCard(event.target);
        if (card) show(card);
    }

    function leave(event) {
        if (activeCard && findCard(event.target) === activeCard && findCard(event.relatedTarget) !== activeCard) hide();
    }

    document.addEventListener('pointerover', enter, true);
    document.addEventListener('pointerout', leave, true);
    document.addEventListener('focusin', enter);
    document.addEventListener('focusout', leave);
    document.addEventListener('keydown', event => { if (event.key === 'Escape') hide(); });
    document.addEventListener('scroll', hide, true);
    window.addEventListener('resize', hide);
})();
