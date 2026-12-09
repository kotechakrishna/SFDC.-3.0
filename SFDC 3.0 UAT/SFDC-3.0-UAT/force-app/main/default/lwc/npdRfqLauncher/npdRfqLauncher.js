import { LightningElement, api } from 'lwc';

const RFQ_TILES = {
    create:  '#ZRFQ01_SEM-display',
    update:  '#ZRFQ02_SEM-display',
    display: '#ZRFQ03_SEM-display'
};

export default class NpdRfqLauncher extends LightningElement {
    @api fioriBaseUrl = 'https://qawdfiori.pgpfirst.com/sap/bc/ui2/flp?saml2=disabled&sap-client=500&sap-language=EN';

    handleClick(event) {
        const tile = event.target.dataset.tile;
        const hash = RFQ_TILES[tile];
        if (hash) {
            window.open(this.fioriBaseUrl + hash, '_blank');
        }
    }
}