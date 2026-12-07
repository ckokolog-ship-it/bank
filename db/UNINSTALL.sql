-- UNINSTALL.sql -- everything of the bank out (the tables with their rows): as its owner
--   sqlplus bank/<password>@FREEPDB1 @UNINSTALL.sql
set feedback off
whenever sqlerror continue
-- the general ledger (its companies read the employers of the payroll: first)
drop view if exists gl_check;
drop view if exists gl_cc_v;
drop view if exists gl_year_v;
drop view if exists gl_py_run_v;
drop view if exists gl_entry_v;
drop package if exists gl_report;
drop package if exists gl_core;
drop table if exists gl_py_map purge;
drop table if exists gl_bank_map purge;
drop table if exists gl_bank purge;
drop table if exists gl_line purge;
drop table if exists gl_entry purge;
drop table if exists gl_vat purge;
drop table if exists gl_cc_key_part purge;
drop table if exists gl_cc_key purge;
drop table if exists gl_cost_center purge;
drop table if exists gl_counter purge;
drop table if exists gl_period purge;
drop table if exists gl_journal purge;
drop table if exists gl_account purge;
drop table if exists gl_company purge;
-- the payroll (its rows read accounts and entries of the bank: first)
drop view if exists py_payslip_v;
drop view if exists py_check;
drop package if exists py_core;
drop table if exists py_time purge;
drop table if exists py_lookup purge;
drop table if exists py_scale purge;
drop table if exists py_model_param purge;
drop table if exists py_contract_var purge;
drop table if exists py_result purge;
drop table if exists py_run_emp purge;
drop table if exists py_run_input purge;
drop table if exists py_run purge;
drop table if exists py_contract purge;
drop table if exists py_employee purge;
drop table if exists py_employer purge;
drop table if exists py_type_item purge;
drop table if exists py_type purge;
drop table if exists py_item purge;
drop table if exists py_tax_reduction purge;
drop table if exists py_tax_scale purge;
drop table if exists py_param purge;
drop table if exists py_model purge;
drop package if exists bk_rag;
drop table if exists bk_ai_question_src purge;
drop table if exists bk_ai_question purge;
drop table if exists bk_ai_doc purge;
drop package if exists bk_vec;
begin
  dbms_vector.drop_onnx_model('BK_EMBED', true);
exception
  when others then
    null;
end;
/
drop view if exists bk_ai_spend12_v;
drop view if exists bk_ai_spend_v;
drop table if exists bk_ai_hit purge;
drop table if exists bk_ai_entry_text purge;
drop table if exists bk_ai_phrase purge;
drop table if exists bk_ai_category purge;
drop package if exists bk_ai;
begin
  dbms_data_mining.drop_model('BK_AI_FRAUD', true);
exception
  when others then
    null;
end;
/
drop view if exists bk_ai_alert_v;
drop view if exists bk_ai_features;
drop table if exists bk_ai_alert purge;
drop package if exists bk_auth;
drop package if exists bk_report;
drop package if exists bk_text;
drop package if exists bk_core;
drop view if exists bk_account_v;
drop view if exists bk_rule_v;
drop view if exists bk_card_v;
drop view if exists bk_ccard_v;
drop view if exists bk_branch_v;
drop view if exists bk_branch_cash;
drop view if exists bk_loan_v;
drop view if exists bk_currency_v;
drop view if exists bk_cc_statement_v;
drop view if exists bk_customer_account_v;
drop view if exists bk_statement_line;
drop view if exists bk_limits;
drop view if exists bk_check;
drop view if exists bk_statement;
drop view if exists bk_value_balance;
drop table if exists bk_ln_schedule purge;
drop table if exists bk_loan purge;
drop table if exists bk_ln_product purge;
drop table if exists bk_ln_index purge;
drop table if exists bk_cc_statement purge;
drop table if exists bk_cc_auth purge;
drop table if exists bk_ccard purge;
drop table if exists bk_cc_product purge;
drop table if exists bk_card purge;
drop table if exists bk_atm_note purge;
drop table if exists bk_atm purge;
drop table if exists bk_session purge;
drop table if exists bk_user purge;
drop table if exists bk_rule purge;
drop table if exists bk_capital purge;
drop table if exists bk_accrual purge;
drop table if exists bk_accrual_new purge;
drop table if exists bk_capital_new purge;
drop table if exists bk_calendar purge;
drop table if exists bk_line purge;
drop table if exists bk_entry cascade constraints purge;
drop table if exists bk_voucher_no purge;
drop function if exists bk_voucher_grp;
drop table if exists bk_day purge;
drop table if exists bk_holder purge;
drop table if exists bk_account purge;
drop table if exists bk_rate purge;
drop table if exists bk_product purge;
drop table if exists bk_customer purge;
drop table if exists bk_branch purge;
drop table if exists bk_gl purge;
drop table if exists bk_setting purge;
drop table if exists bk_fx_rate purge;
drop table if exists bk_currency purge;
prompt == BANK UNINSTALL OK
exit
