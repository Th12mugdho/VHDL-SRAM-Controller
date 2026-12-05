--------------------------------------------------------------------------------
-- Project     : VHDL-Based SRAM Controller
-- File        : tb_sram_controller.vhd
-- Description : Self-checking testbench for sram_controller.
--
--               * 100 MHz clock, 4-cycle active-low reset
--               * Behavioral 8 x 8-bit SRAM model on the bidirectional bus
--               * Write/read-back of all 8 addresses (000..111)
--               * Simultaneous read + write request (read must win)
--               * Check that the losing write did not corrupt memory
--               * Prints TOTAL / PASSED / FAILED counters at the end
--
-- Course      : EEE413 Digital System Design, BRAC University (Summer 2026)
-- Authors     : Group 15, see README.md
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_sram_controller is
end entity tb_sram_controller;

architecture Behavioral of tb_sram_controller is

    --------------------------------------------------------------------
    -- Constants
    --------------------------------------------------------------------
    constant CLK_PERIOD_C   : time     := 10 ns;
    constant WAIT_CYCLES_C  : positive := 3;
    constant RESET_CYCLES_C : positive := 4;
    constant ADDR_WIDTH_C   : integer  := 3;
    constant DATA_WIDTH_C   : integer  := 8;

    --------------------------------------------------------------------
    -- Signals
    --------------------------------------------------------------------
    signal clk       : std_logic := '0';
    signal reset_n   : std_logic := '0';
    signal read_req  : std_logic := '0';
    signal write_req : std_logic := '0';
    signal addr      : std_logic_vector(2 downto 0) := (others => '0');
    signal data_in   : std_logic_vector(7 downto 0) := (others => '0');
    signal data_out  : std_logic_vector(7 downto 0);
    signal ready     : std_logic;
    signal busy      : std_logic;
    signal done      : std_logic := '0';
    signal sram_addr : std_logic_vector(2 downto 0);
    signal sram_data : std_logic_vector(7 downto 0);
    signal ce_n      : std_logic;
    signal oe_n      : std_logic;
    signal we_n      : std_logic;

    --------------------------------------------------------------------
    -- Test monitoring signals
    --------------------------------------------------------------------
    signal test_count     : integer   := 0;
    signal pass_count     : integer   := 0;
    signal fail_count     : integer   := 0;
    signal addr_width     : integer   := ADDR_WIDTH_C;
    signal data_width     : integer   := DATA_WIDTH_C;
    signal wait_cycles    : integer   := WAIT_CYCLES_C;
    signal reset_cycles   : integer   := RESET_CYCLES_C;
    signal clk_period     : time      := CLK_PERIOD_C;
    signal previous_ready : std_logic := '1';
    signal sim_done       : boolean   := false;

    --------------------------------------------------------------------
    -- 8-byte SRAM model
    --------------------------------------------------------------------
    type ram_type is array (0 to 7) of std_logic_vector(7 downto 0);

    signal SRAM_MEMORY : ram_type := (
        0 => x"00",
        1 => x"00",
        2 => x"00",
        3 => x"00",
        4 => x"00",
        5 => x"00",
        6 => x"00",
        7 => x"00"
    );

begin

    --------------------------------------------------------------------
    -- Device Under Test
    --------------------------------------------------------------------
    DUT : entity work.sram_controller(RTL)
        generic map (
            WAIT_CYCLES => WAIT_CYCLES_C
        )
        port map (
            clk       => clk,
            rst_n     => reset_n,
            req_rd    => read_req,
            req_wr    => write_req,
            host_addr => addr,
            host_din  => data_in,
            ready     => ready,
            host_dout => data_out,
            sram_addr => sram_addr,
            ce_n      => ce_n,
            oe_n      => oe_n,
            we_n      => we_n,
            sram_dq   => sram_data
        );

    --------------------------------------------------------------------
    -- Busy indication
    --------------------------------------------------------------------
    busy <= not ready;

    --------------------------------------------------------------------
    -- 100 MHz clock
    --------------------------------------------------------------------
    CLOCK_GEN : process
    begin
        while not sim_done loop
            clk <= '0';
            wait for CLK_PERIOD_C / 2;

            clk <= '1';
            wait for CLK_PERIOD_C / 2;
        end loop;

        wait;
    end process;

    --------------------------------------------------------------------
    -- DONE pulse
    --------------------------------------------------------------------
    DONE_MONITOR : process(clk, reset_n)
    begin
        if reset_n = '0' then
            previous_ready <= '1';
            done           <= '0';

        elsif rising_edge(clk) then
            done <= '0';

            if previous_ready = '0' and ready = '1' then
                done <= '1';
            end if;

            previous_ready <= ready;
        end if;
    end process;

    --------------------------------------------------------------------
    -- SRAM read model
    --
    -- SRAM drives the bidirectional data bus only during READ:
    -- CE_n = 0, OE_n = 0, WE_n = 1
    --------------------------------------------------------------------
    sram_data <= SRAM_MEMORY(to_integer(unsigned(sram_addr)))
        when (ce_n = '0' and oe_n = '0' and we_n = '1')
        else (others => 'Z');

    --------------------------------------------------------------------
    -- SRAM write model
    --------------------------------------------------------------------
    SRAM_WRITE_MODEL : process(clk)
    begin
        if rising_edge(clk) then
            if ce_n = '0' and we_n = '0' then
                SRAM_MEMORY(to_integer(unsigned(sram_addr))) <= sram_data;
            end if;
        end if;
    end process;

    --------------------------------------------------------------------
    -- Main stimulus
    --------------------------------------------------------------------
    STIMULUS : process

        ----------------------------------------------------------------
        -- ACTIVE-LOW RESET PROCEDURE
        --
        -- Reset is held active for an exact number of complete clock
        -- cycles instead of an arbitrary "wait for 25 ns".
        --
        -- RESET_CYCLES_C = 4:
        --   reset_n = 0 from 0 ns until about 40 ns
        --   reset_n = 1 after the falling edge following 4 clock cycles
        --
        -- All requests and inputs are also forced to safe values while
        -- reset is active.
        ----------------------------------------------------------------
        procedure RESET_DUT is
        begin
            reset_n   <= '0';
            read_req  <= '0';
            write_req <= '0';
            addr      <= (others => '0');
            data_in   <= (others => '0');

            -- Hold reset active for exactly RESET_CYCLES_C clock cycles.
            for i in 1 to RESET_CYCLES_C loop
                wait until rising_edge(clk);
            end loop;

            -- Release reset away from the active rising clock edge.
            wait until falling_edge(clk);
            reset_n <= '1';

            -- Give the controller one rising edge to enter normal IDLE.
            wait until rising_edge(clk);
        end procedure;

        ----------------------------------------------------------------
        -- Write one byte
        ----------------------------------------------------------------
        procedure WRITE_BYTE (
            constant A : in natural;
            constant D : in std_logic_vector(7 downto 0)
        ) is
        begin
            wait until falling_edge(clk);
            addr      <= std_logic_vector(to_unsigned(A, addr'length));
            data_in   <= D;
            read_req  <= '0';
            write_req <= '1';

            -- Request accepted at next rising edge.
            wait until rising_edge(clk);

            -- Keep request HIGH for one clock.
            wait until falling_edge(clk);
            write_req <= '0';

            -- Wait until controller completes operation.
            wait until ready = '1';

            -- Allow completion state to return to IDLE.
            wait until rising_edge(clk);
        end procedure;

        ----------------------------------------------------------------
        -- Read one byte and verify it
        ----------------------------------------------------------------
        procedure READ_AND_CHECK (
            constant A        : in natural;
            constant EXPECTED : in std_logic_vector(7 downto 0)
        ) is
        begin
            wait until falling_edge(clk);
            addr      <= std_logic_vector(to_unsigned(A, addr'length));
            read_req  <= '1';
            write_req <= '0';

            wait until rising_edge(clk);
            wait until falling_edge(clk);
            read_req <= '0';

            wait until ready = '1';
            wait for 1 ns;

            test_count <= test_count + 1;

            if data_out = EXPECTED then
                pass_count <= pass_count + 1;
                report "READ PASS: address=" &
                       integer'image(A) &
                       " data=" &
                       integer'image(to_integer(unsigned(data_out)))
                    severity note;
            else
                fail_count <= fail_count + 1;
                report "READ FAIL: address=" &
                       integer'image(A) &
                       " expected=" &
                       integer'image(to_integer(unsigned(EXPECTED))) &
                       " received=" &
                       integer'image(to_integer(unsigned(data_out)))
                    severity error;
            end if;

            wait until rising_edge(clk);
        end procedure;

        ----------------------------------------------------------------
        -- Simultaneous read/write request
        --
        -- READ has priority in the controller.
        ----------------------------------------------------------------
        procedure SIMULTANEOUS_RW_CHECK (
            constant A        : in natural;
            constant WRITE_D  : in std_logic_vector(7 downto 0);
            constant EXPECTED : in std_logic_vector(7 downto 0)
        ) is
        begin
            wait until falling_edge(clk);
            addr      <= std_logic_vector(to_unsigned(A, addr'length));
            data_in   <= WRITE_D;
            read_req  <= '1';
            write_req <= '1';

            wait until rising_edge(clk);
            wait until falling_edge(clk);
            read_req  <= '0';
            write_req <= '0';

            wait until ready = '1';
            wait for 1 ns;

            test_count <= test_count + 1;

            if data_out = EXPECTED then
                pass_count <= pass_count + 1;
                report "SIMULTANEOUS R/W PASS: READ has priority"
                    severity note;
            else
                fail_count <= fail_count + 1;
                report "SIMULTANEOUS R/W FAIL"
                    severity error;
            end if;

            wait until rising_edge(clk);
        end procedure;

    begin

        ----------------------------------------------------------------
        -- Reset
        ----------------------------------------------------------------
        RESET_DUT;

        ----------------------------------------------------------------
        -- Alternating write/read tests over the full address range
        ----------------------------------------------------------------
        WRITE_BYTE(0, x"AB");
        READ_AND_CHECK(0, x"AB");

        WRITE_BYTE(1, x"5E");
        READ_AND_CHECK(1, x"5E");

        WRITE_BYTE(2, x"C3");
        READ_AND_CHECK(2, x"C3");

        WRITE_BYTE(3, x"3C");
        READ_AND_CHECK(3, x"3C");

        WRITE_BYTE(4, x"F0");
        READ_AND_CHECK(4, x"F0");

        WRITE_BYTE(5, x"0F");
        READ_AND_CHECK(5, x"0F");

        WRITE_BYTE(6, x"96");
        READ_AND_CHECK(6, x"96");

        WRITE_BYTE(7, x"69");
        READ_AND_CHECK(7, x"69");

        ----------------------------------------------------------------
        -- Simultaneous read/write test
        ----------------------------------------------------------------
        SIMULTANEOUS_RW_CHECK(3, x"FF", x"3C");

        ----------------------------------------------------------------
        -- Verify address 3 was not overwritten
        ----------------------------------------------------------------
        READ_AND_CHECK(3, x"3C");

        ----------------------------------------------------------------
        -- End simulation
        ----------------------------------------------------------------
        wait for 20 ns;

        report "==============================================" severity note;
        report "SRAM CONTROLLER TESTBENCH COMPLETED"            severity note;
        report "TOTAL TESTS = " & integer'image(test_count)     severity note;
        report "PASSED      = " & integer'image(pass_count)     severity note;
        report "FAILED      = " & integer'image(fail_count)     severity note;
        report "==============================================" severity note;

        sim_done <= true;
        wait;
    end process;

end architecture Behavioral;
