--------------------------------------------------------------------------------
-- Project     : VHDL-Based SRAM Controller
-- File        : sram_controller.vhd
-- Description : FSM-based controller for an 8-word x 8-bit asynchronous,
--               single-port SRAM.
--
--               * 4-state Moore FSM: IDLE -> READ_S / WRITE_S -> DONE_S -> IDLE
--               * Registered address and write data (stable for the whole
--                 transaction)
--               * Configurable access time through the WAIT_CYCLES generic
--               * Active-low SRAM controls: ce_n, oe_n, we_n
--               * Tri-state bidirectional data bus, driven only in WRITE_S
--               * Read has priority when req_rd and req_wr arrive together
--               * Asynchronous, active-low reset (rst_n)
--
-- Course      : EEE413 Digital System Design, BRAC University (Summer 2026)
-- Authors     : Group 15, see README.md
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity sram_controller is
    generic (
        WAIT_CYCLES : positive := 3          -- clock cycles spent in READ_S / WRITE_S
    );
    port (
        -- Host (CPU) interface
        clk       : in    std_logic;
        rst_n     : in    std_logic;                     -- async, active-low
        req_rd    : in    std_logic;                     -- read request
        req_wr    : in    std_logic;                     -- write request
        host_addr : in    std_logic_vector(2 downto 0);  -- word address 0..7
        host_din  : in    std_logic_vector(7 downto 0);  -- write data
        ready     : out   std_logic;                     -- '1' in IDLE / DONE_S
        host_dout : out   std_logic_vector(7 downto 0);  -- registered read data

        -- SRAM interface
        sram_addr : out   std_logic_vector(2 downto 0);
        ce_n      : out   std_logic;                     -- chip enable   (active-low)
        oe_n      : out   std_logic;                     -- output enable (active-low)
        we_n      : out   std_logic;                     -- write enable  (active-low)
        sram_dq   : inout std_logic_vector(7 downto 0)   -- bidirectional data bus
    );
end sram_controller;

architecture RTL of sram_controller is

    type state_type is (
        IDLE,
        READ_S,
        WRITE_S,
        DONE_S
    );

    signal state : state_type := IDLE;

    signal addr_reg :
        std_logic_vector(2 downto 0) := (others => '0');
    signal write_data_reg :
        std_logic_vector(7 downto 0) := (others => '0');
    signal read_data_reg :
        std_logic_vector(7 downto 0) := (others => '0');
    signal wait_counter :
        integer range 0 to WAIT_CYCLES - 1 := 0;

begin

    ----------------------------------------------------------------------------
    -- Moore outputs: decoded from the current state only
    ----------------------------------------------------------------------------
    sram_addr <= addr_reg;
    host_dout <= read_data_reg;

    ready <= '1'
        when (state = IDLE or state = DONE_S)
        else '0';

    -- Tri-state driver: the controller owns the bus only while writing
    sram_dq <= write_data_reg
        when state = WRITE_S
        else (others => 'Z');

    ce_n <= '0'
        when (state = READ_S or state = WRITE_S)
        else '1';

    oe_n <= '0'
        when state = READ_S
        else '1';

    we_n <= '0'
        when state = WRITE_S
        else '1';

    ----------------------------------------------------------------------------
    -- State register, wait counter and datapath registers
    ----------------------------------------------------------------------------
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            state          <= IDLE;
            addr_reg       <= (others => '0');
            write_data_reg <= (others => '0');
            read_data_reg  <= (others => '0');
            wait_counter   <= 0;

        elsif rising_edge(clk) then
            case state is

                when IDLE =>
                    wait_counter <= 0;
                    if req_rd = '1' then                -- read has priority
                        addr_reg <= host_addr;
                        state    <= READ_S;
                    elsif req_wr = '1' then
                        addr_reg       <= host_addr;
                        write_data_reg <= host_din;
                        state          <= WRITE_S;
                    else
                        state <= IDLE;
                    end if;

                when READ_S =>
                    if wait_counter < WAIT_CYCLES - 1 then
                        wait_counter <= wait_counter + 1;
                        state        <= READ_S;
                    else
                        read_data_reg <= sram_dq;       -- capture on last wait cycle
                        wait_counter  <= 0;
                        state         <= DONE_S;
                    end if;

                when WRITE_S =>
                    if wait_counter < WAIT_CYCLES - 1 then
                        wait_counter <= wait_counter + 1;
                        state        <= WRITE_S;
                    else
                        wait_counter <= 0;
                        state        <= DONE_S;
                    end if;

                when DONE_S =>
                    wait_counter <= 0;
                    state        <= IDLE;

                when others =>
                    state        <= IDLE;
                    wait_counter <= 0;

            end case;
        end if;
    end process;

end RTL;
