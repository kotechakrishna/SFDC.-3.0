@isTest
private class InvoiceWrapperClassTest1 {

    @isTest
    static void testInvoiceWrapperInitialization() {
        InvoiceWrapperClass.InvoiceWrapper invoiceWrapper = new InvoiceWrapperClass.InvoiceWrapper();
        
        invoiceWrapper.Opp_Code = 'OPP001';
        invoiceWrapper.Opp_Name = 'Opportunity Name';
        //invoiceWrapper.SO_ref_Id = 'SO12345';
       // invoiceWrapper.Cust_ref_PO = 1000.50;
       // invoiceWrapper.Cust_ref_PODate = '2023-10-01';
        invoiceWrapper.Order_Status = 'Pending';
        invoiceWrapper.Order_type = 'Online';
        //invoiceWrapper.Opp_Id = 'Opp123';
        invoiceWrapper.OPP_RECORDTYPE = 'Standard';
        invoiceWrapper.Order_Id = 'Order123';
        
         invoiceWrapper.CONTRACT ='Contact';
		invoiceWrapper.SALES_ORDER ='0010005047';
		invoiceWrapper.PO_NUMBER ='12345678';
		invoiceWrapper.PO_DATE= '2023-10-01';
        invoiceWrapper.OPP_RECORDID='006H3000002zcTJIAY';
        
        List<InvoiceWrapperClass.ORDER_ITEMS> orderItems = new List<InvoiceWrapperClass.ORDER_ITEMS>();
        InvoiceWrapperClass.ORDER_ITEMS orderItem = new InvoiceWrapperClass.ORDER_ITEMS();
        orderItem.ORDER_ITEM = 001;
        orderItem.OLI_ID = 'OLI123';
        orderItem.MATERIAL_DES = 'Material Description';
        orderItem.ITEM_STATUS = 'Available';
        orderItem.ITEM_QTY = 10;
        orderItem.UOM = 'Pieces';
        orderItem.ITEM_QTY_BAL = 5;
        orderItem.OPP_CODE='PGP-0001078-2025';
		orderItem.OPP_RECORDID='006H3000002zcTJIAY';
		orderItem.ORDER_ID='a0BH3000000Iv6mMAC';
         orderItem.SALES_ORDER='0010219605';
		orderItem.SALES_ORDER_OLD='0010162718';
        
        List<InvoiceWrapperClass.DEL_ITEMS> delItems = new List<InvoiceWrapperClass.DEL_ITEMS>();
        InvoiceWrapperClass.DEL_ITEMS delItem = new InvoiceWrapperClass.DEL_ITEMS();
        delItem.DELIVERY = 'DEL123';
        delItem.DEL_STATUS = 'In Progress';
        delItem.DEL_ITEM = 1;
        delItem.DEL_ITEM_STATUS = 'Pending';
        delItem.DEL_ITEM_QTY = 10;
        delItem.UOM = 'Pieces';
        delItem.PGI_DATE = System.today().format();
        delItem.INVOICE = 'Inv123';
        delItem.INVOICE_DATE = System.today().format();
        delItem.INVOICE_DUE_DATE = System.today().format();
        delItem.INVOICE_STATUS = 'Not Generated';
        delItem.INVOICE_AMOUNT = 500.00;
        delItem.INVOICE_CURR = 'USD';
        delItem.COLLECT_STATUS = 'Not Collected';
        delItem.COLLECT_AMOUNT = 0.00;
        
		

        delItems.add(delItem);
        orderItem.DEL_ITEMS = delItems;
        orderItems.add(orderItem);
        
        invoiceWrapper.ORDER_ITEMS = orderItems;


    }

    @isTest
    static void testInvoiceResponseWrapperInitialization() {
        InvoiceWrapperClass.InvoiceResponseWrapper responseWrapper1 = new InvoiceWrapperClass.InvoiceResponseWrapper('success', 'Invoice created successfully', 'Inv123', 'SAP123');

    }
}