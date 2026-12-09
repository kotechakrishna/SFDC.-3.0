@isTest
public class SoResponseWrapperTest {

    @isTest
    static void testSoResponseWrapper() {
        // Create an instance of E_RETURN
        SoResponseWrapper.E_RETURN eReturn = new SoResponseWrapper.E_RETURN();
        
        // Set values for E_RETURN fields
        eReturn.TYPE = 'S';
        eReturn.ID = 'ID123';
        eReturn.MESSAGE = 'Opportunity updated in SAP';
        eReturn.LOG_NO = 'LOG001';
        eReturn.LOG_MSG_NO = '000000';
        eReturn.MESSAGE_V1 = 'Message Part 1';
        eReturn.MESSAGE_V2 = 'Message Part 2';
        eReturn.MESSAGE_V3 = 'Message Part 3';
        eReturn.MESSAGE_V4 = 'Message Part 4';
        eReturn.PARAMETER = 'Param';
        eReturn.ROW = '0';
        eReturn.FIELD = 'Field1';
        
        // Create an instance of eReturnWrapper and assign E_RETURN
        SoResponseWrapper.eReturnWrapper eReturnWrapper = new SoResponseWrapper.eReturnWrapper();
        eReturnWrapper.E_RETURN = eReturn;
        
        // Perform assertions to verify the values
        System.assertEquals('S', eReturnWrapper.E_RETURN.TYPE, 'The TYPE should be set correctly.');
        System.assertEquals('ID123', eReturnWrapper.E_RETURN.ID, 'The ID should be set correctly.');
        System.assertEquals('Opportunity updated in SAP', eReturnWrapper.E_RETURN.MESSAGE, 'The MESSAGE should be set correctly.');
        System.assertEquals('LOG001', eReturnWrapper.E_RETURN.LOG_NO, 'The LOG_NO should be set correctly.');
        System.assertEquals('000000', eReturnWrapper.E_RETURN.LOG_MSG_NO, 'The LOG_MSG_NO should be set correctly.');
        System.assertEquals('Message Part 1', eReturnWrapper.E_RETURN.MESSAGE_V1, 'The MESSAGE_V1 should be set correctly.');
        System.assertEquals('Message Part 2', eReturnWrapper.E_RETURN.MESSAGE_V2, 'The MESSAGE_V2 should be set correctly.');
        System.assertEquals('Message Part 3', eReturnWrapper.E_RETURN.MESSAGE_V3, 'The MESSAGE_V3 should be set correctly.');
        System.assertEquals('Message Part 4', eReturnWrapper.E_RETURN.MESSAGE_V4, 'The MESSAGE_V4 should be set correctly.');
        System.assertEquals('Param', eReturnWrapper.E_RETURN.PARAMETER, 'The PARAMETER should be set correctly.');
        System.assertEquals('0', eReturnWrapper.E_RETURN.ROW, 'The ROW should be set correctly.');
        System.assertEquals('Field1', eReturnWrapper.E_RETURN.FIELD, 'The FIELD should be set correctly.');
    }
}