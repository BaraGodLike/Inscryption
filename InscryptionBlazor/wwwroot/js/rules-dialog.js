export function open(dialog) {
    dialog.showModal();
    dialog.querySelector(".rules-content").scrollTop = 0;
}
