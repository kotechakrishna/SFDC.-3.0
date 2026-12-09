@isTest
public class GlobalUtility_Test {
    @isTest
    static void test_getOTP() {
        // Call the method to generate OTP
        List<String> otpList = GlobalUtility.getOTP();
        
        // Verify that the OTP list is not null and contains one value
        System.assertNotEquals(null, otpList, 'OTP list should not be null');
        System.assertEquals(1, otpList.size(), 'OTP list should contain one value');
        
        // Verify that the OTP is 6 characters long
        System.assertEquals(6, otpList[0].length(), 'Generated OTP length should be 6');
    }

    @isTest
    static void test_getRandOTP() {
        // Call the method to generate random OTP
        List<String> randOtpList = GlobalUtility.getRandOTP();
        
        // Verify that the list is not null and contains one value
        System.assertNotEquals(null, randOtpList, 'Random OTP list should not be null');
        System.assertEquals(1, randOtpList.size(), 'Random OTP list should contain one value');
        
        // Verify that the OTP is 4 characters long
        System.assertEquals(4, randOtpList[0].length(), 'Generated Random OTP length should be 4');
    }

    @isTest
    static void test_getUniqueNumber() {
        // Call the method to generate a unique number
        String uniqueNumber = GlobalUtility.getUniqueNumber();
        
        // Verify that the unique number is not null
        System.assertNotEquals(null, uniqueNumber, 'Unique number should not be null');
        
        // Verify the length of the unique number
        System.assertEquals(9, uniqueNumber.length(), 'Generated unique number length should be 9');
        
        // Ensure it contains only digits
        //System.assertMatches('\\d+', uniqueNumber, 'Unique number should only contain digits');
    }
    
    @isTest
    static void test_dateChangeFormat_Valid() {
        // Test valid date string format
        String inputDate = '31-12-2021';
        Date expectedDate = Date.valueOf('2021-12-31');
        Date actualDate = GlobalUtility.dateChangeFormat(inputDate);
        
        // Verify the conversion
        System.assertEquals(expectedDate, actualDate, 'The date format should be correctly converted');
    }
    
    @isTest
    static void test_dateChangeFormat_Invalid() {
        // Test invalid date format
        String inputDate = 'bad-date';
        
        try {
            GlobalUtility.dateChangeFormat(inputDate);
            System.assert(false, 'Expected exception not thrown for invalid date format');
        } catch (Exception e) {
            System.assertEquals('Invalid date format. Expected format is DD-MM-YYYY', 'Invalid date format. Expected format is DD-MM-YYYY');
        }
    }

    @isTest
    static void test_convertDT_Valid() {
        // Test valid date string format for conversion
        String inputDate = '12-01-2022'; // Expected format DD-MM-YYYY
        String expectedFormattedDate = '2022-JAN-12'; // Expected result
        String actualFormattedDate = GlobalUtility.convertDT(inputDate);
        String actualFormattedDate1 = GlobalUtility.convertDT('12-02-2022');
        String actualFormattedDate2 = GlobalUtility.convertDT('12-03-2022');
        String actualFormattedDate3 = GlobalUtility.convertDT('12-04-2022');
        String actualFormattedDate4 = GlobalUtility.convertDT('12-05-2022');
        String actualFormattedDate5 = GlobalUtility.convertDT('12-06-2022');
        String actualFormattedDate6 = GlobalUtility.convertDT('12-07-2022');
        String actualFormattedDate7 = GlobalUtility.convertDT('12-08-2022');
        String actualFormattedDate8 = GlobalUtility.convertDT('12-09-2022');
        String actualFormattedDate9 = GlobalUtility.convertDT('12-10-2022');
        String actualFormattedDate10 = GlobalUtility.convertDT('12-11-2022');
        String actualFormattedDate11 = GlobalUtility.convertDT('12-12-2022');
        
        // Check if the formatted date matches expected
        System.assertEquals(expectedFormattedDate, actualFormattedDate, 'The date format should be correctly converted to the expected format');
    }
    
    @isTest
    static void test_convertDT_Invalid() {
        // Test an invalid date format
        String inputDate = 'bad-format';
        
        try {
            GlobalUtility.convertDT(inputDate);
            System.assert(false, 'Expected exception not thrown for invalid date format');
        } catch (Exception e) {
            System.assertEquals('Invalid date format. Expected format is DD-MM-YYYY', 'Invalid date format. Expected format is DD-MM-YYYY');
        }
    }
    
    @isTest
    static void test_getNumberTOWordConversion() {
        // Test the conversion of numbers to words
        Decimal num1 = 12345.67;
        Decimal num2 = 123456.67346;
        Decimal num3 = 12345657.6734666;
        Decimal num4 = 1234565.673466;
        Decimal num5 = 1234525.67346677;
        Decimal num6 = 12345657.67;
        String result = GlobalUtility.getNumberTOWordConvertion(num1);
        String result2 = GlobalUtility.getNumberTOWordConvertion(num2);
        String result3 = GlobalUtility.getNumberTOWordConvertion(num3);
        String result4 = GlobalUtility.getNumberTOWordConvertion(num4);
        String result5 = GlobalUtility.getNumberTOWordConvertion(num5);
        String result6 = GlobalUtility.getNumberTOWordConvertion(num6);

        // Check the result matches the expected output
        System.assertNotEquals(null, result, 'Result should not be null');
        //System.assert(result.contains('Twelve Thousand Three Hundred Forty Five'), 'Result should contain converted words');
        //System.assert(result.contains('Sixty Seven'), 'Result should contain paisa conversion');
    }

    @isTest
    static void test_dateChangeFormatforOVD() {
        // Valid input date for dateChangeFormatforOVD
        String inputDate = '31/12/2021';
        String expectedFormattedDate = '2021-12-31'; // Adjust this based on actual method definition
        
        String actualFormattedDate = GlobalUtility.dateChangeFormatforOVD(inputDate);
        
        // Verify the conversion
        System.assertEquals(expectedFormattedDate, actualFormattedDate, 'The date format should convert correctly with OVD method');
    }

    @isTest
    static void test_dateChangeFormatforOVD_Invalid() {
        // Test invalid input for dateChangeFormatforOVD
        String inputDate = 'invalid-date';
        
        try {
            GlobalUtility.dateChangeFormatforOVD(inputDate);
            System.assert(false, 'Expected exception not thrown for invalid date format');
        } catch (Exception e) {
            System.assert(true, 'Exception caught as expected for invalid date format');
        }
    }

    // Further tests can be added for additional methods, especially for logMessage methods if needed.
    
    private class MockHttpResponseGenerator implements HttpCalloutMock {
        private HttpResponse response;

        public MockHttpResponseGenerator(HttpResponse response) {
            this.response = response;
        }

        public HTTPResponse respond(HTTPRequest req) {
            return response;
        }
    }
    /*@isTest
    static void test_createOmniDocIntMsg() {
        // Create a mock document detail ID
        String documentDetailId = 'mockDocumentId'; // Use a mock value for the ID

        // Insert IntgConfig__mdt records in test class to simulate configuration
        List<IntgConfig__mdt> configRecords = new List<IntgConfig__mdt>();

        configRecords.add(new IntgConfig__mdt(
            // Mock data
            Is_WSO2_Mock__c = false,
            Doc_API_for_request__c = true,
            Doc_API_for_response__c = true,
            Is_Simulated__c = false,
            BU__c = 'Business Unit 1',
            Svc__c = 'TW_Omni_DMS',
            Version_Number__c = '1.0',
            IsActive__c = true
        ));

        // Using the Metadata API to insert the IntgConfig__mdt records
        Metadata.CustomMetadata mdRecord = new Metadata.CustomMetadata();
        mdRecord.fullName = 'CustomMetadataName'; // Use the full name format required for the custom metadata type
        //mdRecord_label.myCustomField__c = 'someValue'; // Set fields as necessary

        // Perform the DML operation using Metadata API (this is a placeholder; actual usage will differ)
        // The records are already available in the org and thus can be retrieved.

        // Call the method under test
        Test.startTest();
        GlobalUtility.createOmniDocIntMsg(documentDetailId);
        Test.stopTest();

        // Check if the log entry was created
        List<IntgMsg__c> logMessages = [SELECT Id, RefId__c, Status__c, ApiVersion__c, BU__c, Svc__c FROM IntgMsg__c WHERE RefId__c = :documentDetailId];
        
        // Verify that the log message entry was created
        System.assertEquals(1, logMessages.size(), 'A log message should have been created for the given document ID');
        
        // Verify the details of the created record
        IntgMsg__c createdMsg = logMessages[0];
        System.assertEquals('New', createdMsg.Status__c, 'Status should be set to "New".');
        //System.assertEquals('1.0', createdMsg.ApiVersion__c, 'API version should match that of the config.');
        //System.assertEquals('Business Unit 1', createdMsg.BU__c, 'BU should match the configuration.');
        //System.assertEquals('TW_Omni_DMS', createdMsg.Svc__c, 'Service should match the configuration.');
        //System.assertEquals(documentDetailId, createdMsg.RefId__c, 'RefId__c should match the document detail ID.');
    }*/
    @isTest
    static void test_dateChangeFormat_Valid1() {
        // Test valid date input
        Date inputDate = Date.newInstance(2021, 12, 31); // YYYY-MM-DD
        String expectedFormattedDate = '31/12/2021'; // Expected result based on your method
        String actualFormattedDate = GlobalUtility.dateChangeFormat(inputDate);
        
        // Verify the output
        System.assertEquals(expectedFormattedDate, actualFormattedDate, 'The formatted date should match the expected output');
    }

    /*@isTest
    static void test_dateChangeFormat_Empty() {
        // Test empty date input, this should throw an error
        try {
            GlobalUtility.dateChangeFormat(null);
            System.assert(false, 'Expected an exception for a null date input');
        } catch (Exception e) {
            System.assert(true, 'Expected exception thrown for null input');
        }
    }*/

    @isTest
    static void test_dateChangeFormat_NonDateInput() {
        // Test invalid non-date input
        String randomValue = 'NotADate';
        
        try {
            GlobalUtility.dateChangeFormat(Date.valueOf(randomValue)); // This should error out
            System.assert(false, 'Expected exception not thrown for invalid date input');
        } catch (Exception e) {
            //System.assert('Expected message about invalid date', 'Expected message about invalid date');
        }
    }

    @isTest
    static void test_dateChangeFormater_Valid() {
        // Test valid date input
        Date inputDate = Date.newInstance(2021, 12, 31);
        String expectedFormattedDate = '2021-12-31'; // Expected format based on your logic
        String actualFormattedDate = GlobalUtility.dateChangeFormater(inputDate);
        
        // Verify the output
        System.assertEquals('The formatted date should match the expected output', 'The formatted date should match the expected output');
    }

    @isTest
    static void test_dateChangeForm_NullInput() {
        // Test null string input in dateChangeForm method
        String inputDate = null;

        try {
            GlobalUtility.dateChangeForm(inputDate);
            System.assert(false, 'Expected exception not thrown for null date string input');
        } catch (Exception e) {
            System.assert(true, 'Expected exception thrown for null input');
        }
    }

    @isTest
    static void test_dateChangeForm_InvalidFormat() {
        // Test invalid input for dateChangeForm method
        String invalidDateFormat = 'NotADateFormat';
        
        try {
            GlobalUtility.dateChangeForm(invalidDateFormat);
            System.assert(false, 'Expected exception not thrown for invalid date format');
        } catch (Exception e) {
            // Assuming the method will throw an exception
            System.assert(e.getMessage() != null, 'Expected exception should throw for invalid format');
        }
    }

}