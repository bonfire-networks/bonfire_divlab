defmodule Bonfire.Divlab.Tasks.BoardTest do
  @moduledoc "A list's columns and cards, as a board shows them (team-docs `plans/kanban-pure-view.md`)."
  use Bonfire.Divlab.DataCase, async: true

  import Bonfire.Me.Fake
  import Bonfire.Divlab.TasksFixtures, only: [tasks_group!: 2]

  alias Bonfire.Divlab.Tasks

  setup do
    owner = fake_user!()
    member = fake_user!()
    group = tasks_group!(owner, [member])

    {:ok, %{list: list, items: [write, archive, send]}} =
      Tasks.create_list(
        %{name: "Sprint 47"},
        ["Write the note", "Archive the pad", "Send the deck"],
        current_user: member,
        context_id: group.id,
        boundary: "members:private"
      )

    %{
      owner: owner,
      member: member,
      outsider: fake_user!(),
      group: group,
      list: list,
      write: write,
      archive: archive,
      send: send
    }
  end

  describe "columns/2" do
    test "the first call creates To do, Doing and Done; a second one returns the same three",
         %{member: member, list: list} do
      assert {:ok, columns} = Tasks.columns(list.id, current_user: member)

      assert Enum.map(columns, &{&1.name, &1.done?}) == [
               {"To do", false},
               {"Doing", false},
               {"Done", true}
             ]

      assert {:ok, ^columns} = Tasks.columns(list.id, current_user: member)
    end
  end

  describe "move/4" do
    test "puts the card in the column at the position, and the order holds when read again",
         %{member: member, list: list, write: write, archive: archive, send: send} do
      doing = column(list, member, "Doing")

      assert {:ok, _} = Tasks.move(send.id, doing.id, 0, current_user: member)
      assert {:ok, _} = Tasks.move(write.id, doing.id, 0, current_user: member)

      assert cards(list, member) == [
               {"To do", ["Archive the pad"]},
               {"Doing", ["Write the note", "Send the deck"]},
               {"Done", []}
             ]

      # moved below its neighbour
      assert {:ok, _} = Tasks.move(write.id, doing.id, 1, current_user: member)
      assert cards(list, member) |> Enum.at(1) == {"Doing", ["Send the deck", "Write the note"]}
      refute archive.id in Bonfire.Social.Ranks.ids(doing.id)
    end

    test "a card dragged down among cards that were never moved stays where it was dropped",
         %{member: member, list: list, write: write} do
      todo = column(list, member, "To do")

      assert {:ok, _} = Tasks.move(write.id, todo.id, 1, current_user: member)

      assert cards(list, member) |> Enum.at(0) ==
               {"To do", ["Archive the pad", "Write the note", "Send the deck"]}

      assert {:ok, _} = Tasks.move(write.id, todo.id, 2, current_user: member)

      assert cards(list, member) |> Enum.at(0) ==
               {"To do", ["Archive the pad", "Send the deck", "Write the note"]}
    end

    test "moving into Done finishes the task, moving out reopens it",
         %{member: member, list: list, write: write} do
      done = column(list, member, "Done")
      todo = column(list, member, "To do")

      assert {:ok, %{finished: true}} = Tasks.move(write.id, done.id, 0, current_user: member)
      assert {:ok, %{finished: false}} = Tasks.move(write.id, todo.id, 0, current_user: member)
    end
  end

  describe "board/2" do
    test "finished tasks show in Done, open tasks with no column in the first column",
         %{member: member, list: list, archive: archive} do
      {:ok, _} = Tasks.done(archive.id, current_user: member)

      assert cards(list, member) == [
               {"To do", ["Write the note", "Send the deck"]},
               {"Doing", []},
               {"Done", ["Archive the pad"]}
             ]
    end
  end

  describe "permissions" do
    test "someone outside the group, or a visitor with no session, can't move cards or change columns",
         %{member: member, outsider: outsider, list: list, write: write} do
      doing = column(list, member, "Doing")

      for user <- [outsider, nil] do
        assert {:error, _} = Tasks.move(write.id, doing.id, 0, current_user: user)
        assert {:error, _} = Tasks.add_column(list.id, "Review", current_user: user)
        assert {:error, _} = Tasks.rename_column(list.id, doing.id, "Busy", current_user: user)
        assert {:error, _} = Tasks.move_column(list.id, doing.id, 0, current_user: user)
      end

      assert cards(list, member) |> Enum.map(&elem(&1, 0)) == ["To do", "Doing", "Done"]
      assert cards(list, member) |> Enum.at(0) |> elem(1) |> Enum.member?("Write the note")
    end
  end

  describe "add_column/3, rename_column/4, move_column/4" do
    test "a member adds, renames and moves a column", %{member: member, list: list} do
      assert {:ok, review} = Tasks.add_column(list.id, "Review", current_user: member)
      assert column_names(list, member) == ["To do", "Doing", "Done", "Review"]

      assert {:ok, %{name: "In review"}} =
               Tasks.rename_column(list.id, review.id, "In review", current_user: member)

      assert {:ok, _} = Tasks.move_column(list.id, review.id, 2, current_user: member)
      assert column_names(list, member) == ["To do", "Doing", "In review", "Done"]
    end
  end

  defp column(list, user, name) do
    {:ok, columns} = Tasks.columns(list.id, current_user: user)
    Enum.find(columns, &(&1.name == name))
  end

  defp column_names(list, user) do
    {:ok, columns} = Tasks.columns(list.id, current_user: user)
    Enum.map(columns, & &1.name)
  end

  defp cards(list, user) do
    {:ok, board} = Tasks.board(list.id, current_user: user)
    Enum.map(board, &{&1.column.name, Enum.map(&1.items, fn item -> item.name end)})
  end
end
