@isTest
public class QuotePriceResponseWrapperTest {

    @isTest
    static void testQuotePriceResponseWrapper() {
        // Create an instance of QuotePriceResponseWrapper
        QuotePriceResponseWrapper responseWrapper = new QuotePriceResponseWrapper();
        
        // Create and set an instance of cls_ET_PRICE_LINE
        responseWrapper.ET_PRICE_LINE = new QuotePriceResponseWrapper.cls_ET_PRICE_LINE();
        
        // Create an array of cls_item and set values
        QuotePriceResponseWrapper.cls_item item1 = new QuotePriceResponseWrapper.cls_item();
        item1.QLIID = 'QLI123';
        item1.ITM_NUMBER = '001';
        item1.MATERIAL = 'Material123';
        item1.QTY = '10';
        item1.COND_ST_NO = '1';
        item1.COND_COUNT = '2';
        item1.COND_TYPE = 'Discount';
        item1.COND_VALUE = '5.00';
        item1.TOTAL_AMOUNT = '95.00';
        item1.CURRENCY2 = 'USD';
        item1.COND_UNIT = 'Unit';
        item1.COND_P_UNT = '1';
        item1.CURR_ISO = 'USD';
        item1.CD_UNT_ISO = 'EA';
        item1.REFOBJTYPE = 'Order';
        item1.REFOBJKEY = '1234567890';
        item1.REFLOGSYS = 'LOGSYS';
        item1.APPLICATIO = 'App';
        item1.CONPRICDAT = '2023-10-01';
        item1.CALCTYPCON = 'A';
        item1.SCALEBASIN = 'X';
        item1.SCALBASVAL = '100';
        item1.UNITMEASUR = 'EA';
        
        responseWrapper.ET_PRICE_LINE.item = new QuotePriceResponseWrapper.cls_item[]{item1};
        
        // Create and set an instance of cls_E_RETURN
        responseWrapper.E_RETURN = new QuotePriceResponseWrapper.cls_E_RETURN();
        responseWrapper.E_RETURN.TYPE = 'S';
        responseWrapper.E_RETURN.CODE = '200';
        responseWrapper.E_RETURN.MESSAGE = 'Operation successful';
        responseWrapper.E_RETURN.LOG_NO = 'LOG123';
        responseWrapper.E_RETURN.LOG_MSG_NO = 'MSG123';
        responseWrapper.E_RETURN.MESSAGE_V1 = 'Message V1';
        responseWrapper.E_RETURN.MESSAGE_V2 = 'Message V2';
        responseWrapper.E_RETURN.MESSAGE_V3 = 'Message V3';
        responseWrapper.E_RETURN.MESSAGE_V4 = 'Message V4';
        
        // Perform assertions to verify the values
        System.assertEquals('QLI123', responseWrapper.ET_PRICE_LINE.item[0].QLIID);
        System.assertEquals('001', responseWrapper.ET_PRICE_LINE.item[0].ITM_NUMBER);
        System.assertEquals('Material123', responseWrapper.ET_PRICE_LINE.item[0].MATERIAL);
        System.assertEquals('10', responseWrapper.ET_PRICE_LINE.item[0].QTY);
        System.assertEquals('1', responseWrapper.ET_PRICE_LINE.item[0].COND_ST_NO);
        System.assertEquals('2', responseWrapper.ET_PRICE_LINE.item[0].COND_COUNT);
        System.assertEquals('Discount', responseWrapper.ET_PRICE_LINE.item[0].COND_TYPE);
        System.assertEquals('5.00', responseWrapper.ET_PRICE_LINE.item[0].COND_VALUE);
        System.assertEquals('95.00', responseWrapper.ET_PRICE_LINE.item[0].TOTAL_AMOUNT);
        System.assertEquals('USD', responseWrapper.ET_PRICE_LINE.item[0].CURRENCY2);
        System.assertEquals('Unit', responseWrapper.ET_PRICE_LINE.item[0].COND_UNIT);
        System.assertEquals('1', responseWrapper.ET_PRICE_LINE.item[0].COND_P_UNT);
        System.assertEquals('USD', responseWrapper.ET_PRICE_LINE.item[0].CURR_ISO);
        System.assertEquals('EA', responseWrapper.ET_PRICE_LINE.item[0].CD_UNT_ISO);
        System.assertEquals('Order', responseWrapper.ET_PRICE_LINE.item[0].REFOBJTYPE);
        System.assertEquals('1234567890', responseWrapper.ET_PRICE_LINE.item[0].REFOBJKEY);
        System.assertEquals('LOGSYS', responseWrapper.ET_PRICE_LINE.item[0].REFLOGSYS);
        System.assertEquals('App', responseWrapper.ET_PRICE_LINE.item[0].APPLICATIO);
        System.assertEquals('2023-10-01', responseWrapper.ET_PRICE_LINE.item[0].CONPRICDAT);
        System.assertEquals('A', responseWrapper.ET_PRICE_LINE.item[0].CALCTYPCON);
        System.assertEquals('X', responseWrapper.ET_PRICE_LINE.item[0].SCALEBASIN);
        System.assertEquals('100', responseWrapper.ET_PRICE_LINE.item[0].SCALBASVAL);
        System.assertEquals('EA', responseWrapper.ET_PRICE_LINE.item[0].UNITMEASUR);
        
        // Assert E_RETURN properties
        System.assertEquals('S', responseWrapper.E_RETURN.TYPE);
        System.assertEquals('200', responseWrapper.E_RETURN.CODE);
        System.assertEquals('Operation successful', responseWrapper.E_RETURN.MESSAGE);
        System.assertEquals('LOG123', responseWrapper.E_RETURN.LOG_NO);
        System.assertEquals('MSG123', responseWrapper.E_RETURN.LOG_MSG_NO);
        System.assertEquals('Message V1', responseWrapper.E_RETURN.MESSAGE_V1);
        System.assertEquals('Message V2', responseWrapper.E_RETURN.MESSAGE_V2);
        System.assertEquals('Message V3', responseWrapper.E_RETURN.MESSAGE_V3);
        System.assertEquals('Message V4', responseWrapper.E_RETURN.MESSAGE_V4);
    }
}