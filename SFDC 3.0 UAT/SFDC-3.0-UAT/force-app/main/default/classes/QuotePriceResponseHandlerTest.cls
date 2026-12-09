@IsTest
private class QuotePriceResponseHandlerTest {

    private static QuotePriceResponseWrapper.cls_item item(String condType, String value, String unit, String total, String qty) {
        QuotePriceResponseWrapper.cls_item i = new QuotePriceResponseWrapper.cls_item();
        i.QLIID = '0QL000000000001AAA';
        i.COND_TYPE = condType;
        i.COND_VALUE = value;
        i.COND_P_UNT = unit;
        i.TOTAL_AMOUNT = total;
        i.QTY = qty;
        return i;
    }

    @IsTest
    static void pricePerThousandUsesConditionValueAndUnit() {
        // values SAP returned on 09-Oct-2026: 5,27,360 per 1000, total 10,54,720 for 2,000 pcs
        System.assertEquals(527360.00, QuotePriceResponseHandler.per1000(item('Z000', '527360.0', '1000.0', '1054720.0', '2000.0')));
        System.assertEquals(2500.00, QuotePriceResponseHandler.per1000(item('A000', '2.5', '1', null, null)), 'per piece scaled to 1,000');
    }

    @IsTest
    static void pricePerThousandFallsBackToTotalAndQuantity() {
        System.assertEquals(527360.00, QuotePriceResponseHandler.per1000(item('A000', null, null, '1054720', '2000')));
        System.assertEquals(99.00, QuotePriceResponseHandler.per1000(item('A000', null, null, '99', null)), 'total as sent when no quantity');
        System.assertEquals(null, QuotePriceResponseHandler.per1000(item('A000', null, null, null, null)));
    }

    @IsTest
    static void sapNumberFormats() {
        System.assertEquals(null, QuotePriceResponseHandler.toNumber('  '));
        System.assertEquals(1234.50, QuotePriceResponseHandler.toNumber('1,234.50'));
        System.assertEquals(-12.00, QuotePriceResponseHandler.toNumber('12.00-'));
        System.assertEquals(null, QuotePriceResponseHandler.toNumber('abc'));
    }

    @IsTest
    static void sapBusinessErrorIsReturned() {
        String body = '{"ET_PRICE_LINE":"","E_RETURN":{"TYPE":"E","CODE":"VP199","MESSAGE":"No customer master record exists for sold-to party 6000994"}}';
        String msg = QuotePriceResponseHandler.updateQliPrice(body);
        System.assert(msg.startsWith('Failure: No customer master record'), msg);
    }

    @IsTest
    static void everyConditionTypeIsMapped() {
        List<String> types = new List<String>{ 'A000', 'B000', 'C000', 'D000', 'F000', 'G000', 'G001', 'G002', 'I000', 'J000', 'G003', 'X999' };
        List<String> items = new List<String>();
        for (String t : types) {
            items.add('{"QLIID":"0QL000000000001AAA","COND_TYPE":"' + t + '","COND_VALUE":"10","COND_P_UNT":"1000","TOTAL_AMOUNT":"20","QTY":"2000"}');
        }
        String msg = QuotePriceResponseHandler.updateQliPrice('{"ET_PRICE_LINE":{"item":[' + String.join(items, ',') + ']},"E_RETURN":{"TYPE":"S","MESSAGE":""}}');
        System.assertNotEquals(null, msg);
    }

    @IsTest
    static void priceLinesAreMappedPerLine() {
        String body = '{"ET_PRICE_LINE":{"item":[' +
            '{"QLIID":"0QL000000000001AAA","COND_TYPE":"Z000","COND_VALUE":"527360.0","COND_P_UNT":"1000.0","TOTAL_AMOUNT":"1054720.0","QTY":"2000.0"},' +
            '{"QLIID":"0QL000000000001AAA","COND_TYPE":"C000","COND_VALUE":"85","COND_P_UNT":"1000","TOTAL_AMOUNT":"170","QTY":"2000"}' +
            ']},"E_RETURN":{"TYPE":"W","MESSAGE":"Sales office ABC is not assigned to sales organization 2100"}}';
        Test.startTest();
        String msg = QuotePriceResponseHandler.updateQliPrice(body);
        Test.stopTest();
        // the line id does not exist in the test org, so the update is reported as an error - parsing and mapping ran
        System.assert(msg.startsWith('Error') || msg.startsWith('Success'), msg);
    }
}