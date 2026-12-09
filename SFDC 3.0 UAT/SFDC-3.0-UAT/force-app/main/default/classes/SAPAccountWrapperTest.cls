@isTest
public class SAPAccountWrapperTest {
	@isTest
    static void testSAPAccountWrapper() {
        // Create an instance of SAPAccountWrapper
        SAPAccountWrapper sapAccount = new SAPAccountWrapper();
        
        // Set values for SAPAccountWrapper fields
        sapAccount.NAME_ORG1 = 'PGP';
        sapAccount.ACC_TYPE = 1;
        sapAccount.CITY1 = 'Jaipur';
        sapAccount.COUNTRY = 'India';
        sapAccount.CUSTOMER_CODE = 'CUST1234';
        sapAccount.REGION = 'Rajasthan';
        sapAccount.STREET = '54';
        sapAccount.POST_CODE1 = '12345';
        sapAccount.BP_GROUP = 'BP_GROUP';
        sapAccount.IND_GST = 'GST123456';
        sapAccount.IND_PAN = 'PAN123456';
        sapAccount.EU_VAT = 'VAT123456';
        sapAccount.EU_VAT_CERT = 'CERT123456';
        sapAccount.SL_VAT = 'SLVAT123456';
        sapAccount.SL_SVAT = 'SVAT123456';
        sapAccount.EXP_DATE =  date.valueof('2023-12-31'); 
        
        // Create an instance of AttachmentWrapper and set values
        SAPAccountWrapper.AttachmentWrapper attachment = new SAPAccountWrapper.AttachmentWrapper();
        attachment.File_Name = 'TestFile.pdf';
        attachment.File_Base64 = 'VGhpcyBpcyBhIHRlc3QgZmlsZQ=='; // This is a base64-encoded string representing 'This is a test file'
        attachment.File_Type = 'application/pdf';
        
        // Assign the attachment to the SAPAccountWrapper
        sapAccount.Attachments.add(attachment);
        //sapAccount.Attachment = attachment;
        
        // Perform assertions to verify the values
        System.assertEquals('PGP', sapAccount.NAME_ORG1);
        System.assertEquals(1, sapAccount.ACC_TYPE);
        System.assertEquals('Jaipur', sapAccount.CITY1);
        System.assertEquals('India', sapAccount.COUNTRY);
        System.assertEquals('CUST1234', sapAccount.CUSTOMER_CODE);
        System.assertEquals('Rajasthan', sapAccount.REGION);
        System.assertEquals('54', sapAccount.STREET);
        System.assertEquals('12345', sapAccount.POST_CODE1);
        System.assertEquals('BP_GROUP', sapAccount.BP_GROUP);
        System.assertEquals('GST123456', sapAccount.IND_GST);
        System.assertEquals('PAN123456', sapAccount.IND_PAN);
        System.assertEquals('VAT123456', sapAccount.EU_VAT);
        System.assertEquals('CERT123456', sapAccount.EU_VAT_CERT);
        System.assertEquals('SLVAT123456', sapAccount.SL_VAT);
        System.assertEquals('SVAT123456', sapAccount.SL_SVAT);
        System.assertEquals( date.valueof('2023-12-31'), sapAccount.EXP_DATE);
        
        // Assert the attachment properties
        //System.assertNotNull(sapAccount.Attachment);
        //System.assertEquals('TestFile.pdf', sapAccount.Attachment.File_Name);
        //System.assertEquals('VGhpcyBpcyBhIHRlc3QgZmlsZQ==', sapAccount.Attachment.File_Base64);
        //System.assertEquals('application/pdf', sapAccount.Attachment.File_Type);
    }
}