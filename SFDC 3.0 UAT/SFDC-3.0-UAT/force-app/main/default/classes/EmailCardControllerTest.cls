@IsTest
private class EmailCardControllerTest {

    @IsTest
    static void recordUrlIsNullWithoutRecord() {
        EmailCardController ctrl = new EmailCardController();
        Assert.isNull(ctrl.recordUrl, 'No record id means no link');
    }

    @IsTest
    static void recordUrlIsOrgDomainPlusRecordId() {
        EmailCardController ctrl = new EmailCardController();
        ctrl.cardRecordId = UserInfo.getUserId();
        Assert.areEqual(
            URL.getOrgDomainUrl().toExternalForm() + '/' + UserInfo.getUserId(),
            ctrl.recordUrl,
            'Link is My Domain + / + record id'
        );
    }

    @IsTest
    static void footerIsCustomerOnlyForCustomerVariant() {
        EmailCardController ctrl = new EmailCardController();
        Assert.isFalse(ctrl.isCustomerFooter, 'Null variant is the internal footer');
        ctrl.footerType = 'internal';
        Assert.isFalse(ctrl.isCustomerFooter, 'internal variant');
        ctrl.footerType = 'Customer';
        Assert.isTrue(ctrl.isCustomerFooter, 'Customer variant is case-insensitive');
    }

    @IsTest
    static void badgeColoursPerTone() {
        assertTone('success', '#EBF7EE', '#2E844A', '#A8D5B5');
        assertTone('DANGER', '#FDECEE', '#BA0517', '#F0A8AF');
        assertTone('info', '#E8F3FC', '#0176D3', '#A9CDEF');
        assertTone('warning', '#FFF4E5', '#9A5B00', '#F5C26B');
        assertTone('neutral', '#F4F6F9', '#5B6B7D', '#DDE3EA');
    }

    @IsTest
    static void badgeColoursFallBackToNeutral() {
        assertTone(null, '#F4F6F9', '#5B6B7D', '#DDE3EA');
        assertTone('unknown-tone', '#F4F6F9', '#5B6B7D', '#DDE3EA');
    }

    private static void assertTone(String tone, String background, String color, String border) {
        EmailCardController ctrl = new EmailCardController();
        ctrl.toneName = tone;
        Assert.areEqual(background, ctrl.badgeBackground, 'background for ' + tone);
        Assert.areEqual(color, ctrl.badgeColor, 'text colour for ' + tone);
        Assert.areEqual(border, ctrl.badgeBorder, 'border for ' + tone);
    }
}